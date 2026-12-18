# /pay/:token - a payment request from a vendor, paid on our site by the signed-in customer it was sent to.
# The card is saved for the vendor's future charges, as Stripe Checkout did before.
class PaymentLinksController < ApplicationController
  require "stripe"
  Stripe.api_key = ENV["STRIPE_SECRET_KEY"]

  protect_from_forgery with: :exception
  before_action :load_link
  before_action :require_owner!
  limit_card_attempts only: :intent

  def show
    @address_defaults = Payments::CustomerShipping.address_defaults(
      name: @customer.name, line1: @customer.line1, line2: @customer.line2, city: @customer.city,
      state: @customer.state, postal_code: @customer.postal_code, country: @customer.country
    )
  end

  def intent
    return render(json: { error: "This payment has already been made." }, status: :unprocessable_entity) if @link.paid?

    Payments::CustomerShipping.save_from_address_element(customer_id: @customer.customer_id, stripe_account: @acct, value: params[:shipping]) if params[:shipping].present?
    shipping = Payments::CustomerShipping.for_payment_intent(customer_id: @customer.customer_id, stripe_account: @acct)

    pi = reusable_intent
    if pi
      pi = Stripe::PaymentIntent.update(pi.id, { shipping: shipping }.compact, { stripe_account: @acct }) if shipping
    else
      pi = Stripe::PaymentIntent.create(
        {
          amount: @link.amount_cents,
          currency: @link.currency,
          customer: @customer.customer_id,
          payment_method_types: ["card"],
          setup_future_usage: "off_session",
          application_fee_amount: (@link.fee_cents if @link.fee_cents.positive?),
          description: [@link.name, @link.description].compact_blank.join(" - ").first(500).presence,
          shipping: shipping,
          metadata: { source: "payment_link", payment_link_id: @link.id, customer_record_id: @customer.id },
          payment_method_options: { card: { request_three_d_secure: @vendor.require_3ds? ? "any" : "automatic" } }
        }.compact,
        { stripe_account: @acct, idempotency_key: "payment-link-#{@link.id}-#{SecureRandom.uuid}" }
      )
      @link.update!(payment_intent_id: pi.id)
    end
    if card_submitted?
      return render_card_result(Payments::OnSiteCard.confirm_payment(
        params: params, intent_id: pi.id, return_url: payment_link_complete_url(@link.token), stripe_account: @acct
      ))
    end
    render json: { client_secret: pi.client_secret }
  rescue Stripe::StripeError => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  def complete
    return redirect_to(payment_link_path(@link.token), alert: "Payment not found.") if params[:payment_intent].blank?

    pi = Stripe::PaymentIntent.retrieve({ id: params[:payment_intent].to_s, expand: ["payment_method"] }, { stripe_account: @acct })
    if pi.id != @link.payment_intent_id
      redirect_to payment_link_path(@link.token), alert: "Payment not found."
    elsif pi.status == "succeeded"
      @link.update!(status: "paid", paid_at: Time.current) unless @link.paid?
      save_card(pi.payment_method)
      @customer.update(last_payment_id: pi.id, last_payment_amount: pi.amount / 100.0,
                       last_payment_currency: pi.currency, last_payment_date: Time.at(pi.created).to_date)
      redirect_to customer_portal_path, flash: { success: "Payment of #{format('%.2f', pi.amount / 100.0)} #{pi.currency.upcase} was successful." }
    elsif pi.status == "processing"
      redirect_to customer_portal_path, notice: "Your payment is processing."
    else
      redirect_to payment_link_path(@link.token), alert: "The payment was not completed. Your card was not charged."
    end
  rescue Stripe::StripeError => e
    redirect_to payment_link_path(@link.token), alert: e.message
  end

  private

  def load_link
    @link = PaymentLink.find_by(token: params[:token].to_s)
    return redirect_to(unauthenticated_root_path, alert: "This payment link is not valid.") if @link.blank? || params[:token].blank?

    @customer = @link.customer
    @vendor   = @link.vendor
    @acct     = @vendor.stripe_user_id.presence if @vendor&.approved?
  end

  def require_owner!
    if request.format.json? && !user_signed_in?
      return render(json: { error: "Please log in again." }, status: :unauthorized)
    end
    return unless sign_in_as_customer_of!(@vendor)
    return unless claim_customer!(@customer)
    return if @acct.present? && @customer.customer_id.present?

    message = "This vendor is not accepting payments right now."
    request.format.json? ? render(json: { error: message }, status: :unprocessable_entity) : redirect_to(customer_portal_path, alert: message)
  end

  # A retry after a declined card reuses the same PaymentIntent instead of creating a new one.
  def reusable_intent
    return nil if @link.payment_intent_id.blank?

    pi = Stripe::PaymentIntent.retrieve(@link.payment_intent_id, { stripe_account: @acct })
    %w[requires_payment_method requires_confirmation requires_action].include?(pi.status) ? pi : nil
  end

  def save_card(pm)
    return if pm.blank?

    Stripe::Customer.update(@customer.customer_id, { invoice_settings: { default_payment_method: pm.id } }, { stripe_account: @acct })
    @customer.update(Payments::CardSetup.card_fields(pm))
  rescue Stripe::StripeError => e
    Rails.logger.error("[payment link #{@link.id}] saving card: #{e.message}")
  end
end
