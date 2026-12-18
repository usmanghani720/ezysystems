# frozen_string_literal: true
module Payments
  # Our own card inputs (CARD_FIELDS=own): the typed card is sent to Stripe from our server.
  #
  # Stripe only accepts this once it has enabled "raw card data APIs" on the account, which needs PCI DSS
  # SAQ D compliance. Without CARD_FIELDS=own the pages use Stripe's single card line (Card Element) instead,
  # and card numbers never reach our server.
  #
  # Card numbers and CVCs are never saved by us and are filtered out of the logs
  # (config/initializers/filter_parameter_logging.rb).
  class RawCard
    require "stripe"

    def self.enabled?
      ENV["CARD_FIELDS"].to_s.strip == "own"
    end

    def self.payment_method(card, stripe_account, billing: nil)
      card = card.respond_to?(:to_unsafe_h) ? card.to_unsafe_h : (card || {}).to_h
      card = card.with_indifferent_access
      billing = billing.respond_to?(:to_unsafe_h) ? billing.to_unsafe_h : (billing || {}).to_h
      billing = billing.with_indifferent_access
      address = (billing[:address] || {}).slice(*CustomerShipping::ADDRESS_KEYS).compact_blank
      details = {
        name:    (card[:name].presence || billing[:name]).to_s.strip.first(200).presence,
        email:   billing[:email].to_s.strip.presence,
        phone:   billing[:phone].to_s.strip.presence,
        address: address.presence
      }.compact
      year = card[:exp_year].to_i
      year += 2000 if year < 100
      Stripe::PaymentMethod.create(
        {
          type: "card",
          card: { number: card[:number].to_s.gsub(/\D/, ""), exp_month: card[:exp_month].to_i, exp_year: year, cvc: card[:cvc].to_s.strip },
          billing_details: details.presence
        }.compact,
        { stripe_account: stripe_account }.compact
      )
    end
  end
end
