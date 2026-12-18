# /stripe_invoice/:id - the customer pays a vendor's invoice on our site instead of Stripe's hosted invoice page.
class InvoicePaymentsController < ApplicationController
  require "stripe"
  Stripe.api_key = ENV["STRIPE_SECRET_KEY"]

  protect_from_forgery with: :exception, only: :pay
  before_action :load_invoice
  before_action :require_owner!
  limit_card_attempts only: :pay

  def show
    @stripe_invoice = Stripe::Invoice.retrieve({ id: @invoice.stripe_invoice_id, expand: ["confirmation_secret"] }, { stripe_account: @acct })
    mark_paid if @stripe_invoice.status == "paid"
    if @customer
      @address_defaults = Payments::CustomerShipping.address_defaults(
        name: @customer.name, line1: @customer.line1, line2: @customer.line2, city: @customer.city,
        state: @customer.state, postal_code: @customer.postal_code, country: @customer.country
      )
    end
  rescue Stripe::StripeError => e
    redirect_to customer_portal_path, alert: e.message
  end

  # Own card fields (CARD_FIELDS=own): pay the invoice's PaymentIntent with the typed card
  def pay
    return render(json: { error: "Card entry is not available." }, status: :unprocessable_entity) unless card_submitted?

    inv = Stripe::Invoice.retrieve({ id: @invoice.stripe_invoice_id, expand: ["confirmation_secret"] }, { stripe_account: @acct })
    secret = inv.confirmation_secret&.client_secret
    return render(json: { error: "This invoice can't be paid. Please contact the vendor." }, status: :unprocessable_entity) if inv.status != "open" || secret.blank?

    render_card_result(Payments::OnSiteCard.confirm_payment(
      params: params, intent_id: secret.split("_secret").first,
      return_url: invoice_payment_complete_url(@invoice.unique_id), stripe_account: @acct
    ))
  rescue Stripe::StripeError => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  # Stripe sends the browser back here; the result comes from the invoice itself, not the URL.
  def complete
    inv = Stripe::Invoice.retrieve(@invoice.stripe_invoice_id, { stripe_account: @acct })
    if inv.status == "paid"
      mark_paid
      redirect_to customer_portal_path, flash: { success: "Invoice paid. Thank you!" }
    else
      pi = params[:payment_intent].present? ? Stripe::PaymentIntent.retrieve(params[:payment_intent].to_s, { stripe_account: @acct }) : nil
      if pi&.status == "processing"
        redirect_to customer_portal_path, notice: "Your payment is processing."
      else
        redirect_to invoice_payment_path(@invoice.unique_id), alert: "The payment was not completed. Your card was not charged."
      end
    end
  rescue Stripe::StripeError => e
    redirect_to invoice_payment_path(@invoice.unique_id), alert: e.message
  end

  private

  def load_invoice
    @invoice = Invoice.find_by(unique_id: params[:id].to_s)
    return redirect_to(unauthenticated_root_path, alert: "This invoice link is not valid.") if @invoice.blank? || params[:id].blank?

    # Invoices created before on-site payment have no Stripe id saved: keep sending them to Stripe's page.
    if @invoice.stripe_invoice_id.blank?
      return redirect_to(@invoice.invoice_url, allow_other_host: true) if @invoice.invoice_url.present?

      redirect_to unauthenticated_root_path, alert: "This invoice link is not valid."
      return
    end

    @customer = @invoice.customer_record
    @vendor   = User.find_by(id: @invoice.user_id)
    @acct     = @vendor.stripe_user_id.presence if @vendor&.approved?
  end

  def require_owner!
    return unless sign_in_as_customer_of!(@vendor)
    return unless claim_customer!(@customer)

    redirect_to customer_portal_path, alert: "This vendor is not accepting payments right now." if @acct.blank?
  end

  def mark_paid
    @invoice.update(status: "paid") unless @invoice.status == "paid"
  end
end
