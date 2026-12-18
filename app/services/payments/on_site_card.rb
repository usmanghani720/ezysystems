# frozen_string_literal: true
module Payments
  # Card entered on our own pages: either Stripe's single card line (the browser turns it into a
  # PaymentMethod on the right Stripe account and sends us params[:payment_method_id]) or, with
  # CARD_FIELDS=own, our own inputs (params[:card], see RawCard). We then confirm on the server.
  #
  # Every method returns where the browser goes next: next_url (done), redirect_url (the bank's
  # 3-D Secure page, which comes back to return_url) or error.
  class OnSiteCard
    require "stripe"
    Result = Struct.new(:next_url, :redirect_url, :error, keyword_init: true)

    def self.submitted?(params)
      params[:payment_method_id].present? || (RawCard.enabled? && params[:card].present?)
    end

    # Save a card for later charges (SetupIntent).
    def self.setup(params:, customer_id:, return_url:, stripe_account: nil, metadata: {})
      if params[:shipping].present?
        CustomerShipping.save_from_address_element(customer_id: customer_id, stripe_account: stripe_account, value: params[:shipping])
      end
      si = Stripe::SetupIntent.create(
        { customer: customer_id, payment_method: payment_method_id(params, stripe_account), payment_method_types: ["card"],
          usage: "off_session", confirm: true, return_url: return_url, metadata: metadata },
        opts(stripe_account)
      )
      outcome(si, return_url, "setup_intent")
    rescue Stripe::CardError => e
      Result.new(error: e.message)
    end

    # Pay an existing PaymentIntent (payment link, invoice).
    def self.confirm_payment(params:, intent_id:, return_url:, stripe_account: nil)
      pi = Stripe::PaymentIntent.confirm(
        intent_id, { payment_method: payment_method_id(params, stripe_account), return_url: return_url }, opts(stripe_account)
      )
      outcome(pi, return_url, "payment_intent")
    rescue Stripe::CardError => e
      Result.new(error: e.message)
    end

    def self.payment_method_id(params, stripe_account)
      return RawCard.payment_method(params[:card], stripe_account, billing: params[:billing]).id if RawCard.enabled? && params[:card].present?

      params[:payment_method_id].to_s
    end

    def self.outcome(intent, return_url, param)
      case intent.status
      when "succeeded", "processing", "requires_capture"
        Result.new(next_url: "#{return_url}#{return_url.include?('?') ? '&' : '?'}#{param}=#{intent.id}")
      when "requires_action"
        url = intent.next_action&.redirect_to_url&.url
        url ? Result.new(redirect_url: url) : Result.new(error: "Your bank needs to confirm this card in a way this page doesn't support. Please try another card.")
      else
        err = intent.respond_to?(:last_setup_error) ? intent.last_setup_error : intent.last_payment_error
        Result.new(error: err&.message || "The card was declined. Please try another card.")
      end
    end

    def self.opts(stripe_account)
      { stripe_account: stripe_account }.compact
    end
    private_class_method :payment_method_id, :outcome, :opts
  end
end
