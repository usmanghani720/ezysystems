# frozen_string_literal: true
module Payments
  # Single source of truth for shipping/recipient details: the Stripe Customer.
  #
  #   * sync_from_checkout_session  -> copies the address the customer typed in
  #                                    Checkout onto Customer.shipping
  #   * backfill_from_checkout_history -> one-time fix for existing customers
  #   * for_payment_intent          -> builds the `shipping:` hash for a new
  #                                    PaymentIntent from Customer.shipping
  #                                    (falls back to Customer.address / name / phone)
  class CustomerShipping
    require "stripe"

    ADDRESS_KEYS = %w[line1 line2 city state postal_code country].freeze
    SYNC_FLAG    = "shipping_source" # Customer metadata key: "checkout" | "no_checkout_address"

    # Returns a hash ready for PaymentIntent `shipping:`, or nil when the
    # customer has no usable address on file (Stripe requires name + line1).
    def self.for_payment_intent(customer_id: nil, stripe_account: nil, stripe_customer: nil)
      cust = stripe_customer
      if cust.nil?
        return nil if customer_id.blank?
        cust = Stripe::Customer.retrieve(customer_id, { stripe_account: stripe_account })
      end
      cust = backfill_from_checkout_history(cust, stripe_account: stripe_account)
      from_customer(cust)
    end

    # Saves the address from our on-site form (Stripe Address Element value) as the customer's shipping.
    # Also marks the customer so the Checkout history backfill never overwrites it.
    def self.save_from_address_element(customer_id:, value:, stripe_account: nil)
      value = value.to_unsafe_h if value.respond_to?(:to_unsafe_h)
      value = (value || {}).with_indifferent_access
      addr  = (value[:address] || {}).slice(*ADDRESS_KEYS).compact_blank
      return nil if value[:name].blank? || addr["line1"].blank?

      shipping = { name: value[:name].to_s.first(200), phone: value[:phone].presence, address: addr }.compact
      Stripe::Customer.update(
        customer_id,
        { shipping: shipping, metadata: { SYNC_FLAG => "on_site" } },
        { stripe_account: stripe_account }.compact
      )
      shipping
    end

    # Address Element defaultValues from what we already know about a customer
    def self.address_defaults(name:, line1: nil, line2: nil, city: nil, state: nil, postal_code: nil, country: nil)
      address = { line1: line1, line2: line2, city: city, state: state, postal_code: postal_code }.compact_blank
      address[:country] = country if %w[US ID AU SG].include?(country)
      { name: name.presence, address: address.presence }.compact.presence
    end

    def self.from_customer(cust)
      return nil if cust.nil? || cust["deleted"]

      ship  = cust["shipping"]
      addr  = ship && ship["address"]
      name  = ship && ship["name"]
      phone = ship && ship["phone"]

      # No shipping saved on the customer -> fall back to their billing address.
      addr = cust["address"] if line1_of(addr).blank?
      return nil if line1_of(addr).blank?

      name = name.presence || cust["name"].presence
      return nil if name.blank?

      {
        name:    name,
        phone:   phone.presence || cust["phone"].presence,
        address: ADDRESS_KEYS.each_with_object({}) { |k, h| v = addr[k]; h[k.to_sym] = v if v.present? }
      }.compact
    end

    # Call after a Checkout Session completes. Copies the collected shipping
    # details onto the Stripe Customer so later off-session charges can use them.
    # Returns the shipping hash that was saved, or nil if the session had none.
    def self.sync_from_checkout_session(session, customer_id:, stripe_account: nil)
      return nil if session.nil? || customer_id.blank?

      details = shipping_details_of(session)
      addr    = details && details["address"]
      return nil if line1_of(addr).blank?

      cd    = session["customer_details"]
      phone = details["phone"].presence || (cd && cd["phone"]).presence
      name  = details["name"].presence || (cd && cd["name"]).presence

      shipping = {
        name:    name,
        phone:   phone,
        address: ADDRESS_KEYS.each_with_object({}) { |k, h| v = addr[k]; h[k.to_sym] = v if v.present? }
      }.compact

      # Stripe requires a recipient name on Customer.shipping; keep the existing one if Checkout didn't send it.
      if shipping[:name].blank?
        existing = Stripe::Customer.retrieve(customer_id, { stripe_account: stripe_account })
        shipping[:name] = (existing["shipping"] && existing["shipping"]["name"]).presence || existing["name"]
      end
      return nil if shipping[:name].blank?

      Stripe::Customer.update(
        customer_id,
        { shipping: shipping, metadata: { SYNC_FLAG => "checkout", "shipping_checkout_session" => session["id"] } },
        { stripe_account: stripe_account }
      )
      shipping
    end

    # Existing customers: their Checkout address was never copied onto the Customer.
    # The first time we need it, find their latest completed Checkout Session that
    # collected shipping and copy it over. The Customer is flagged afterwards, so
    # this lookup happens only once per customer (pass force: true to redo it).
    # Returns the (possibly refreshed) Stripe Customer.
    def self.backfill_from_checkout_history(cust, stripe_account: nil, force: false)
      return cust if cust.nil? || cust["deleted"] || cust["id"].blank?

      meta = cust["metadata"]
      return cust if !force && meta && meta[SYNC_FLAG].present?

      sessions = Stripe::Checkout::Session.list(
        { customer: cust["id"], status: "complete", limit: 100 },
        { stripe_account: stripe_account }
      )
      latest = sessions.data
                       .select { |sess| line1_of(shipping_details_of(sess)&.[]("address")).present? }
                       .max_by { |sess| sess["created"].to_i }

      synced = latest && sync_from_checkout_session(latest, customer_id: cust["id"], stripe_account: stripe_account)
      unless synced
        # Nothing collected in Checkout: keep whatever shipping the vendor entered, and don't look again.
        Stripe::Customer.update(cust["id"], { metadata: { SYNC_FLAG => "no_checkout_address" } }, { stripe_account: stripe_account })
      end

      Stripe::Customer.retrieve(cust["id"], { stripe_account: stripe_account })
    rescue Stripe::StripeError => e
      Rails.logger.error("[shipping backfill] #{cust && cust['id']}: #{e.message}") if defined?(Rails)
      cust
    end

    def self.shipping_details_of(session)
      return nil if session.nil?
      collected = session["collected_information"]
      (collected && collected["shipping_details"]) || session["shipping_details"]
    end

    def self.line1_of(addr)
      addr && addr["line1"]
    end
    private_class_method :line1_of
  end
end
