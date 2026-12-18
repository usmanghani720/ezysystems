class PaymentMethodsController < ApplicationController
  require "stripe"
  Stripe.api_key = ENV["STRIPE_SECRET_KEY"]
  before_action :authenticate_user!, only: :new
  
    # After a failed charge: the card is replaced by the customer (or vendor) on our site, after logging in.
    def new
      if params[:vendor_id].present? && current_user.admin?
        vendor = User.find_by(id: params[:vendor_id])
        redirect_to users_path, alert: "Payment failed. Ask #{vendor&.email || 'the vendor'} to log in and change their card from their dashboard."
        return
      end

      customer = Customer.find_by(id: params[:customer_id])
      if customer.present? && (current_user.admin? || customer.user_id == current_user.id)
        link = site_url(customer_invite_path(customer.invite_token!))
        redirect_to customers_path, alert: "Payment failed. Send #{customer.name} this link to add a new card: #{link}"
      else
        redirect_to authenticated_root_path
      end
    end
  
    def success
      @customer = Customer.find_by(id: params[:customer_id])
      if @customer.present? && cookies[:transaction_type] == "customer"
        connected_acct_id = User.find(@customer.user_id).try(:stripe_user_id)
        begin
          cs = Stripe::Checkout::Session.retrieve(params[:session_id], { stripe_account: connected_acct_id })
          if cs.setup_intent.present?
            si    = Stripe::SetupIntent.retrieve(cs.setup_intent, { stripe_account: connected_acct_id })
            pm_id = si.payment_method
      
            if pm_id.present?
              @customer.update!(payment_method: pm_id)
              Stripe::Customer.update(
                @customer.customer_id,
                { invoice_settings: { default_payment_method: pm_id } },
                { stripe_account: connected_acct_id }
              )
            end
          end
          begin
            # Save the shipping address entered with the new card onto the Stripe Customer
            Payments::CustomerShipping.sync_from_checkout_session(cs, customer_id: @customer.customer_id, stripe_account: connected_acct_id)
          rescue Stripe::StripeError => e
            Rails.logger.error("[shipping sync] customer #{@customer.id}: #{e.message}")
          end
          @customer.update(customer_card_url: nil)
          redirect_to customers_path, notice: "Card updated."
        rescue => e
          redirect_to customers_path, alert: e.message
        end
      end
    end
  end
  