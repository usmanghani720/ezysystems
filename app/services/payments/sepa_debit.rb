# frozen_string_literal: true
module Payments
  # SEPA Direct Debit from the customer dashboard: the customer saves a bank account (IBAN) once, then pays from it.
  #
  # How it differs from cards:
  #   * EUR only, whatever ENV["CURRENCY"] says
  #   * can't be authorized now and captured later
  #   * stays "processing" for about 6 business days, then succeeds or fails (stripe_webhooks_controller)
  #   * the vendor's Stripe account needs the sepa_debit_payments capability
  class SepaDebit
    require "stripe"

    CAPABILITY       = "sepa_debit_payments"
    CURRENCY         = "eur"
    MIN_AMOUNT_CENTS = 50
    MAX_AMOUNT_CENTS = 1_000_000 # Stripe's limit is 10,000 EUR per payment

    Result = Struct.new(:ok, :payment_method, :message, keyword_init: true)

    # Can this vendor take SEPA payments? Remembered for 10 minutes, so the dashboard doesn't ask Stripe every time.
    def self.available?(stripe_account)
      return false if stripe_account.blank?

      Rails.cache.fetch("sepa-available/#{stripe_account}", expires_in: 10.minutes) do
        capabilities = Stripe::Account.retrieve(stripe_account)["capabilities"]
        (capabilities && capabilities[CAPABILITY]) == "active"
      end
    rescue Stripe::StripeError => e
      Rails.logger.error("[sepa] capability check for #{stripe_account}: #{e.message}")
      false
    end

    # Ask Stripe to switch SEPA on for a vendor. Returns the capability's status ("active", "pending", ...),
    # or nil when Stripe refuses (for example an unsupported country), so vendor sign-up never breaks on it.
    def self.request_capability(stripe_account)
      status = Stripe::Account.update_capability(stripe_account, CAPABILITY, { requested: true })["status"]
      Rails.cache.delete("sepa-available/#{stripe_account}")
      status
    rescue Stripe::StripeError => e
      Rails.logger.error("[sepa] could not request SEPA for #{stripe_account}: #{e.message}")
      nil
    end

    # SetupIntent the browser confirms with the IBAN; Stripe's form shows and records the debit authorization (mandate).
    def self.create_setup_intent(customer_id:, stripe_account:, metadata: {})
      Stripe::SetupIntent.create(
        { customer: customer_id, payment_method_types: ["sepa_debit"], usage: "off_session", metadata: metadata },
        { stripe_account: stripe_account }
      )
    end

    # Checks the SetupIntent is this customer's and succeeded. The customer's default payment method stays the card.
    def self.complete_setup(setup_intent_id:, customer_id:, stripe_account:)
      failed = Result.new(ok: false, message: "The bank account was not saved. Please try again.")
      return failed if setup_intent_id.blank?

      si = Stripe::SetupIntent.retrieve({ id: setup_intent_id.to_s, expand: ["payment_method"] }, { stripe_account: stripe_account })
      pm = si["payment_method"]
      return failed unless si["customer"] == customer_id && si["status"] == "succeeded" && pm && pm["type"] == "sepa_debit"

      Result.new(ok: true, payment_method: pm)
    end

    def self.bank_fields(pm)
      { sepa_payment_method: pm["id"], sepa_last4: pm["sepa_debit"]["last4"], sepa_country: pm["sepa_debit"]["country"] }
    end

    # Starts the debit. The same idempotency_key never debits twice.
    def self.charge(customer_id:, payment_method:, amount_cents:, stripe_account:, idempotency_key:, description:, metadata: {})
      Stripe::PaymentIntent.create(
        {
          amount: amount_cents, currency: CURRENCY, customer: customer_id, payment_method: payment_method,
          payment_method_types: ["sepa_debit"], confirm: true, description: description, metadata: metadata
        },
        { stripe_account: stripe_account, idempotency_key: idempotency_key }
      )
    end

    # "SEPA •••• 3000" for a SEPA charge, nil for any other. Read from the charge, because Stripe
    # takes the payment method off the PaymentIntent when a payment fails.
    def self.label(charge)
      details = charge && charge["payment_method_details"]
      sepa    = details && details["sepa_debit"]
      sepa && "SEPA •••• #{sepa['last4']}"
    end
  end
end
