# The customer's own dashboard: see the saved card, make a payment to the vendor, see past payments.
# Every action works only on current_user.customer_profile; no customer id is ever read from params.
class CustomerPortalController < ApplicationController
  require "stripe"
  Stripe.api_key = ENV["STRIPE_SECRET_KEY"]

  # ApplicationController switches CSRF checks off; these actions move money, so switch them back on.
  protect_from_forgery with: :exception

  before_action :authenticate_user!
  before_action :require_customer!
  before_action :set_profile
  before_action :require_profile!, except: [:index]
  before_action :require_sepa!, only: [:sepa, :sepa_intent, :sepa_saved, :sepa_payment]
  limit_card_attempts only: [:card_intent, :create_payment, :sepa_intent, :sepa_payment]

  MIN_AMOUNT_CENTS = 50 # Stripe's minimum for USD
  AMOUNT_FORMAT    = /\A\d{1,6}(\.\d{1,2})?\z/
  SHOWN_STATUSES   = %w[succeeded processing requires_capture].freeze

  def index
    @payments = []
    return if @profile.blank? || @acct.blank?

    @sepa_available = Payments::SepaDebit.available?(@acct)
    @payment_requests = @profile.payment_links.where(status: "open").order(created_at: :desc).to_a
    @open_invoices = Invoice.where(customer_id: @profile.id.to_s).where.not(stripe_invoice_id: nil)
                            .where("status IS NULL OR status <> 'paid'").order(created_at: :desc).to_a

    @payments = Stripe::PaymentIntent.list(
      { customer: @profile.customer_id, limit: 50, expand: ["data.latest_charge"] },
      { stripe_account: @acct }
    ).data.select { |pi| SHOWN_STATUSES.include?(pi.status) || helpers.failed_sepa_payment?(pi) }
  rescue Stripe::StripeError => e
    Rails.logger.error("[customer portal] payments for customer #{@profile.id}: #{e.message}")
    @payments_error = true
  end

  # Add or replace the saved card, on our site
  def card
    @address_defaults = Payments::CustomerShipping.address_defaults(
      name: @profile.name, line1: @profile.line1, line2: @profile.line2, city: @profile.city,
      state: @profile.state, postal_code: @profile.postal_code, country: @profile.country
    )
  end

  def card_intent
    # The note is saved with the card (in card_saved, after the bank has confirmed if it asks)
    session[card_note_key] = params[:note].to_s.strip.first(1000) if params.key?(:note)
    if card_submitted?
      return render_card_result(Payments::OnSiteCard.setup(
        params: params, customer_id: @profile.customer_id, stripe_account: @acct,
        return_url: customer_portal_card_saved_url, metadata: { source: "customer_dashboard", customer_record_id: @profile.id }
      ))
    end
    si = Payments::CardSetup.create_intent(
      customer_id: @profile.customer_id, stripe_account: @acct, shipping: params[:shipping],
      metadata: { source: "customer_dashboard", customer_record_id: @profile.id }
    )
    render json: { client_secret: si.client_secret }
  rescue Stripe::StripeError => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  def card_saved
    res = Payments::CardSetup.complete(setup_intent_id: params[:setup_intent], customer_id: @profile.customer_id, stripe_account: @acct)
    unless res.ok
      redirect_to customer_portal_card_path, alert: res.message
      return
    end

    @profile.update!(Payments::CardSetup.card_fields(res.payment_method).merge(customer_card_url: nil))
    @profile.update!(note: session.delete(card_note_key)) if session.key?(card_note_key)
    redirect_to customer_portal_path, notice: "Your card has been saved."
  rescue Stripe::StripeError => e
    redirect_to customer_portal_card_path, alert: e.message
  end

  # Creates the PaymentIntent; the browser confirms it with the CVC (and 3-D Secure when the bank asks).
  def create_payment
    if @profile.payment_method.blank?
      return render json: { error: "Please add a card first." }, status: :unprocessable_entity
    end

    cents = amount_cents
    if cents < MIN_AMOUNT_CENTS
      return render json: { error: "Please enter a valid amount (minimum 0.50)." }, status: :unprocessable_entity
    end

    intent = Stripe::PaymentIntent.create(
      {
        amount:         cents,
        currency:       ENV["CURRENCY"].presence || "usd",
        customer:       @profile.customer_id,
        payment_method: @profile.payment_method,
        payment_method_types: ["card"],
        capture_method: "manual", # Pay now only authorizes (holds) the money; the customer or the vendor captures it later
        description:    params[:description].to_s.strip.first(500).presence || "Payment from #{@profile.name}",
        shipping:       Payments::CustomerShipping.for_payment_intent(customer_id: @profile.customer_id, stripe_account: @acct),
        metadata:       { source: "customer_dashboard", customer_record_id: @profile.id, login_user_id: current_user.id },
        payment_method_options: {
          card: {
            require_cvc_recollection: true,
            request_three_d_secure: @vendor.require_3ds? ? "any" : "automatic"
          }
        }
      }.compact,
      { stripe_account: @acct }
    )
    render json: { client_secret: intent.client_secret }
  rescue Stripe::StripeError => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  # The browser lands here after confirming. The result shown comes from Stripe, not from the URL.
  def payment_complete
    pi = Stripe::PaymentIntent.retrieve(params[:payment_intent].to_s, { stripe_account: @acct })
    if pi.customer != @profile.customer_id
      redirect_to customer_portal_path, alert: "Payment not found."
    elsif pi.status == "succeeded"
      # Same columns the vendor's customer list shows (the daily job also refreshes them)
      @profile.update(
        last_payment_id: pi.id, last_payment_amount: pi.amount / 100.0,
        last_payment_currency: pi.currency, last_payment_date: Time.at(pi.created).to_date
      )
      redirect_to customer_portal_path, flash: { success: "Payment of #{format('%.2f', pi.amount / 100.0)} #{pi.currency.upcase} was successful." }
    elsif pi.status == "requires_capture"
      redirect_to customer_portal_path, flash: { success: "#{format('%.2f', pi.amount / 100.0)} #{pi.currency.upcase} is authorized and held on your card. " \
                                                        "It is taken when you click Confirm payment below, or when #{@vendor.name.presence || 'the business'} captures it." }
    elsif pi.status == "processing"
      redirect_to customer_portal_path, notice: "Your payment is processing."
    else
      redirect_to customer_portal_path, alert: "The payment was not completed. Your card was not charged."
    end
  rescue Stripe::StripeError => e
    redirect_to customer_portal_path, alert: e.message
  end

  # The note shared with the vendor (also saved together with a new card)
  def note
    @profile.update!(note: params[:note].to_s.strip.first(1000))
    redirect_to customer_portal_path, notice: "Note saved."
  end

  # Confirm a payment this customer authorized with Pay now: the held money is taken.
  def capture_payment
    pi = Stripe::PaymentIntent.retrieve(params[:id].to_s, { stripe_account: @acct })
    unless pi.customer == @profile.customer_id && pi.metadata["source"] == "customer_dashboard" && pi.status == "requires_capture"
      return redirect_to(customer_portal_path, alert: "This payment can't be confirmed.")
    end

    res = Payments::CapturePaymentIntent.call(payment_intent_id: pi.id, stripe_account: @acct, idempotency_key: "capture-#{pi.id}")
    return redirect_to(customer_portal_path, alert: res.message || "The payment could not be confirmed.") unless res.ok

    @profile.update(last_payment_id: pi.id, last_payment_amount: pi.amount / 100.0,
                    last_payment_currency: pi.currency, last_payment_date: Date.current)
    redirect_to customer_portal_path, flash: { success: "Payment of #{format('%.2f', pi.amount / 100.0)} #{pi.currency.upcase} confirmed." }
  rescue Stripe::StripeError => e
    redirect_to customer_portal_path, alert: e.message
  end

  # Pay with SEPA: save a bank account (IBAN), then pay from it. Always in EUR.
  def sepa
    @bank_saved = @profile.sepa_payment_method.present?
    @show_bank_form = !@bank_saved || params[:change].present?
  end

  def sepa_intent
    si = Payments::SepaDebit.create_setup_intent(
      customer_id: @profile.customer_id, stripe_account: @acct,
      metadata: { source: "customer_dashboard_sepa", customer_record_id: @profile.id }
    )
    render json: { client_secret: si.client_secret }
  rescue Stripe::StripeError => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  def sepa_saved
    res = Payments::SepaDebit.complete_setup(setup_intent_id: params[:setup_intent], customer_id: @profile.customer_id, stripe_account: @acct)
    return redirect_to(customer_portal_sepa_path, alert: res.message) unless res.ok

    @profile.update!(Payments::SepaDebit.bank_fields(res.payment_method))
    redirect_to customer_portal_sepa_path, notice: "Your bank account has been saved. You can pay from it now."
  rescue Stripe::StripeError => e
    redirect_to customer_portal_sepa_path, alert: e.message
  end

  # Starts the debit. The page sends the same request_id when it repeats a payment, so a retry can't debit twice.
  def sepa_payment
    if @profile.sepa_payment_method.blank?
      return render json: { error: "Please add a bank account first." }, status: :unprocessable_entity
    end
    unless params[:request_id].to_s.match?(/\A[\w-]{8,64}\z/)
      return render json: { error: "Please refresh the page and try again." }, status: :unprocessable_entity
    end

    cents = amount_cents
    unless cents.between?(Payments::SepaDebit::MIN_AMOUNT_CENTS, Payments::SepaDebit::MAX_AMOUNT_CENTS)
      return render json: { error: "Please enter an amount between 0.50 and 10,000.00 EUR." }, status: :unprocessable_entity
    end

    pi = Payments::SepaDebit.charge(
      customer_id: @profile.customer_id, payment_method: @profile.sepa_payment_method, amount_cents: cents,
      stripe_account: @acct, idempotency_key: "sepa-#{@profile.id}-#{params[:request_id]}",
      description: params[:description].to_s.strip.first(500).presence || "Payment from #{@profile.name}",
      metadata: { source: "customer_dashboard_sepa", customer_record_id: @profile.id, login_user_id: current_user.id }
    )
    unless %w[processing succeeded].include?(pi.status)
      return render json: { error: "The payment could not be started. Please check your bank account details." }, status: :unprocessable_entity
    end

    flash[:success] = "Your SEPA payment of #{format('%.2f', pi.amount / 100.0)} EUR was submitted. Your bank usually takes about 6 business days to confirm it."
    render json: { next_url: customer_portal_path }
  rescue Stripe::APIConnectionError, Stripe::APIError => e
    # We don't know whether Stripe got the request. Not a 422, so the page repeats it with the same request_id.
    Rails.logger.error("[sepa] payment for customer #{@profile.id}: #{e.message}")
    render json: { error: "We could not reach the payment service. Please press Pay again; you will not be charged twice." }, status: :bad_gateway
  rescue Stripe::StripeError => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  private

  # The typed amount in cents, 0 when it isn't a valid amount
  def amount_cents
    amount = params[:amount].to_s.strip
    amount.match?(AMOUNT_FORMAT) ? (BigDecimal(amount) * 100).to_i : 0
  end

  def card_note_key
    "card_note_#{@profile.id}"
  end

  def require_customer!
    redirect_to authenticated_root_path, alert: "This page is only for customers." unless current_user.customer?
  end

  def set_profile
    @profile = current_user.customer_profile
    @vendor  = @profile&.vendor
    # No connected account, or vendor switched off by the admin: payments are closed.
    @acct    = @vendor.stripe_user_id.presence if @vendor&.approved?
  end

  def require_profile!
    return if @profile&.customer_id.present? && @acct.present?

    refuse(@profile.blank? ? "Please add your details first." : "This vendor is not accepting payments right now.")
  end

  def require_sepa!
    refuse("SEPA payments are not available for this vendor yet.") unless Payments::SepaDebit.available?(@acct)
  end

  def refuse(message)
    respond_to do |format|
      format.json { render json: { error: message }, status: :unprocessable_entity }
      format.any  { redirect_to customer_portal_path, alert: message }
    end
  end
end
