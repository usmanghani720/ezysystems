# frozen_string_literal: true
module Payments
  # Saving a card entered on our site (Payment Element in "setup" mode).
  #   create_intent -> SetupIntent the browser confirms with the card (and 3-D Secure if the bank asks)
  #   complete      -> checks the SetupIntent belongs to this customer and succeeded, makes the card the default
  class CardSetup
    require "stripe"
    Result = Struct.new(:ok, :payment_method, :message, keyword_init: true)

    def self.create_intent(customer_id:, stripe_account: nil, shipping: nil, metadata: {})
      CustomerShipping.save_from_address_element(customer_id: customer_id, stripe_account: stripe_account, value: shipping) if shipping.present?
      Stripe::SetupIntent.create(
        { customer: customer_id, payment_method_types: ["card"], usage: "off_session", metadata: metadata },
        { stripe_account: stripe_account }.compact
      )
    end

    def self.complete(setup_intent_id:, customer_id:, stripe_account: nil)
      return Result.new(ok: false, message: "The card was not saved. Please try again.") if setup_intent_id.blank?

      opts = { stripe_account: stripe_account }.compact
      si = Stripe::SetupIntent.retrieve({ id: setup_intent_id.to_s, expand: ["payment_method"] }, opts)
      return Result.new(ok: false, message: "We could not save that card. Please try again.") if si.customer != customer_id
      return Result.new(ok: false, message: "The card was not saved. Please try again.") unless si.status == "succeeded"

      pm = si.payment_method
      Stripe::Customer.update(customer_id, { invoice_settings: { default_payment_method: pm.id } }, opts)
      Result.new(ok: true, payment_method: pm)
    end

    def self.card_fields(pm)
      card = pm.respond_to?(:card) ? pm.card : nil
      { payment_method: pm.id, brand: card&.brand, last4: card&.last4 }
    end
  end
end
