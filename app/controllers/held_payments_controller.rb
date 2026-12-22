# /held_payments - a vendor's payments that are authorized (money held on the card) but not captured yet:
# from customers' "Pay now" on their dashboard, and from the vendor's own Create Payment > Authorize only.
# The vendor captures (all or part) or releases each hold. Card holds expire on their own after about 7 days.
class HeldPaymentsController < ApplicationController
  require "stripe"
  Stripe.api_key = ENV["STRIPE_SECRET_KEY"]

  protect_from_forgery with: :exception
  before_action :authenticate_user!
  before_action :require_vendor!

  def index
    @held = Stripe::PaymentIntent.list({ limit: 100 }, { stripe_account: @acct }).data.select { |pi| pi.status == "requires_capture" }
    @customers = Customer.where(user_id: current_user.id, customer_id: @held.map(&:customer).compact).index_by(&:customer_id)
  rescue Stripe::StripeError => e
    @held = []
    @customers = {}
    flash.now[:error] = e.message
  end

  # Capture the held money; a smaller amount captures part of it and releases the rest.
  def capture
    pi = held_intent or return
    amount = params[:amount].to_s.strip
    cents = nil
    if amount.present?
      cents = amount.match?(/\A\d{1,6}(\.\d{1,2})?\z/) ? (BigDecimal(amount) * 100).to_i : 0
      unless cents.positive? && cents <= pi.amount_capturable
        return redirect_to(held_payments_path, alert: "Enter an amount up to #{format('%.2f', pi.amount_capturable / 100.0)}, or leave it blank to capture all of it.")
      end
    end

    res = Payments::CapturePaymentIntent.call(payment_intent_id: pi.id, stripe_account: @acct,
                                              idempotency_key: "capture-#{pi.id}", amount_to_capture_cents: cents)
    return redirect_to(held_payments_path, alert: res.message || "Capture failed.") unless res.ok

    taken = cents || pi.amount_capturable
    if (customer = Customer.find_by(user_id: current_user.id, customer_id: pi.customer))
      customer.update(last_payment_id: pi.id, last_payment_amount: taken / 100.0,
                      last_payment_currency: pi.currency, last_payment_date: Date.current)
    end
    redirect_to held_payments_path, notice: "Captured #{format('%.2f', taken / 100.0)} #{pi.currency.upcase}."
  rescue Stripe::StripeError => e
    redirect_to held_payments_path, alert: e.message
  end

  # Cancel the hold: nothing is taken and the customer's bank releases the money.
  def release
    pi = held_intent or return
    Stripe::PaymentIntent.cancel(pi.id, {}, { stripe_account: @acct })
    redirect_to held_payments_path, notice: "Hold released. Nothing was taken from the card."
  rescue Stripe::StripeError => e
    redirect_to held_payments_path, alert: e.message
  end

  private

  def require_vendor!
    @acct = current_user.stripe_user_id.presence
    redirect_to authenticated_root_path, alert: "This page is only for vendors with a connected Stripe account." unless current_user.vendor? && @acct
  end

  # Only this vendor's own Stripe account is ever used, so another vendor's payment can't be touched here.
  def held_intent
    pi = Stripe::PaymentIntent.retrieve(params[:id].to_s, { stripe_account: @acct })
    return pi if pi.status == "requires_capture"

    redirect_to held_payments_path, alert: "This payment is no longer on hold."
    nil
  end
end
