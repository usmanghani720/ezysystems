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

    def self.payment_method(card, stripe_account)
      card = card.respond_to?(:to_unsafe_h) ? card.to_unsafe_h : (card || {}).to_h
      card = card.with_indifferent_access
      year = card[:exp_year].to_i
      year += 2000 if year < 100
      Stripe::PaymentMethod.create(
        {
          type: "card",
          card: { number: card[:number].to_s.gsub(/\D/, ""), exp_month: card[:exp_month].to_i, exp_year: year, cvc: card[:cvc].to_s.strip },
          billing_details: ({ name: card[:name].to_s.strip.first(200) } if card[:name].present?)
        }.compact,
        { stripe_account: stripe_account }.compact
      )
    end
  end
end
