# frozen_string_literal: true
module Payments
  class OffSessionAuthorize
    require "stripe"
    Stripe.api_key = ENV["STRIPE_SECRET_KEY"]
    Result = Struct.new(:ok, :status, :payment_intent_id, :client_secret, :message, keyword_init: true)

    # Creates an off-session authorization (no funds captured yet).
    # Returns status "requires_capture" if auth holds were placed successfully.
    def self.call(customer_id:, payment_method_id:, amount_cents:, currency:, idempotency_key:, stripe_account:, description: nil, metadata: {}, force_3ds: false, shipping: nil)
      create_args = {
        amount: amount_cents,
        currency: currency,
        customer: customer_id,
        payment_method: payment_method_id,
        off_session: true,          # customer not present
        confirm: true,              # perform the authorization now
        capture_method: "manual",   # <-- key difference: manual capture
        description: description,
        metadata: metadata
      }

      # Shipping / recipient always comes from the Stripe Customer unless a hash is passed explicitly.
      shipping ||= Payments::CustomerShipping.for_payment_intent(customer_id: customer_id, stripe_account: stripe_account)
      create_args[:shipping] = shipping if shipping.present?

      # 3-D Secure: forced by caller (force_3ds) or by the global admin "advanced fraud signals"
      # toggle on platform-account charges.
      if force_3ds || platform_fraud_signal_on?(stripe_account)
        create_args[:payment_method_options] = { card: { request_three_d_secure: "any" } }
      end

      pi = Stripe::PaymentIntent.create(
        create_args,
        { idempotency_key: idempotency_key, stripe_account: stripe_account }
      )

      Result.new(ok: true, status: pi.status, payment_intent_id: pi.id)
    rescue Stripe::CardError => e
      err = e.error
      pi  = err.payment_intent
      Result.new(
        ok: false,
        status: (pi&.status == "requires_action" || err.code == "authentication_required") ? "requires_action" : "failed",
        payment_intent_id: pi&.id,
        client_secret: pi&.client_secret,
        message: err.message
      )
    end

    # True when any admin has switched on "advanced fraud signals" and this is a platform-account charge.
    # Connected-account charges (stripe_account present) are not affected by the platform flag.
    def self.platform_fraud_signal_on?(stripe_account)
      return false if stripe_account.present?
      User.where(role: "admin", advanced_fraud_signal: true).exists?
    end
    private_class_method :platform_fraud_signal_on?
  end
end