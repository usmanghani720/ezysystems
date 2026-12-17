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

  MIN_AMOUNT_CENTS = 50 # Stripe's minimum for USD
  AMOUNT_FORMAT    = /\A\d{1,6}(\.\d{1,2})?\z/
  SHOWN_STATUSES   = %w[succeeded processing requires_capture].freeze

  def index
    @payments = []
    return if @profile.blank? || @acct.blank?

    @payments = Stripe::PaymentIntent.list(
      { customer: @profile.customer_id, limit: 50, expand: ["data.latest_charge"] },
      { stripe_account: @acct }
    ).data.select { |pi| SHOWN_STATUSES.include?(pi.status) }
  rescue Stripe::StripeError => e
    Rails.logger.error("[customer portal] payments for customer #{@profile.id}: #{e.message}")
    @payments_error = true
  end

  # Add or replace the saved card on Stripe's hosted page
  def card
    session = Stripe::Checkout::Session.create(
      {
        mode: "setup",
        customer: @profile.customer_id,
        payment_method_types: ["card"],
        shipping_address_collection: { allowed_countries: ["US", "ID", "AU", "SG"] },
        success_url: "#{customer_portal_card_saved_url}?session_id={CHECKOUT_SESSION_ID}",
        cancel_url: customer_portal_url
      },
      { stripe_account: @acct }
    )
    redirect_to session.url, allow_other_host: true
  rescue Stripe::StripeError => e
    redirect_to customer_portal_path, alert: e.message
  end

  def card_saved
    cs = Stripe::Checkout::Session.retrieve(
      { id: params[:session_id].to_s, expand: ["setup_intent.payment_method"] },
      { stripe_account: @acct }
    )
    pm = cs.setup_intent&.payment_method
    if cs.customer != @profile.customer_id || pm.blank?
      redirect_to customer_portal_path, alert: "We could not save that card. Please try again."
      return
    end

    @profile.update!(payment_method: pm.id, brand: pm.card&.brand, last4: pm.card&.last4, customer_card_url: nil)
    Stripe::Customer.update(
      @profile.customer_id,
      { invoice_settings: { default_payment_method: pm.id } },
      { stripe_account: @acct }
    )
    begin
      Payments::CustomerShipping.sync_from_checkout_session(cs, customer_id: @profile.customer_id, stripe_account: @acct)
    rescue Stripe::StripeError => e
      Rails.logger.error("[shipping sync] customer #{@profile.id}: #{e.message}")
    end
    redirect_to customer_portal_path, notice: "Your card has been saved."
  rescue Stripe::StripeError => e
    redirect_to customer_portal_path, alert: e.message
  end

  # Creates the PaymentIntent; the browser confirms it with the CVC (and 3-D Secure when the bank asks).
  def create_payment
    if @profile.payment_method.blank?
      return render json: { error: "Please add a card first." }, status: :unprocessable_entity
    end

    amount = params[:amount].to_s.strip
    cents  = amount.match?(AMOUNT_FORMAT) ? (BigDecimal(amount) * 100).to_i : 0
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
    elsif pi.status == "processing"
      redirect_to customer_portal_path, notice: "Your payment is processing."
    else
      redirect_to customer_portal_path, alert: "The payment was not completed. Your card was not charged."
    end
  rescue Stripe::StripeError => e
    redirect_to customer_portal_path, alert: e.message
  end

  private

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

    message = @profile.blank? ? "Please add your details first." : "This vendor is not accepting payments right now."
    respond_to do |format|
      format.json { render json: { error: message }, status: :unprocessable_entity }
      format.any  { redirect_to customer_portal_path, alert: message }
    end
  end
end
