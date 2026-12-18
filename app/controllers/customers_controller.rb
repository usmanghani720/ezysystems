# app/controllers/customers_controller.rb
class CustomersController < ApplicationController
  Stripe.api_key = ENV["STRIPE_SECRET_KEY"]
  require "stripe"
  before_action :authenticate_user!
  before_action :require_charge_allowed!

  def create_payment_form
    @customer = Customer.find_by(id: params[:id])
    if @customer.present? && cookies[:transaction_type] == "customer"
      connected_acct_id = User.find_by(id: @customer.try(:user_id)).try(:stripe_user_id)
      begin
        @stripe_customer = Stripe::Customer.retrieve(@customer.try(:customer_id),{stripe_account: connected_acct_id})
      rescue Stripe::CardError => e
        flash[:error] = e.message
        redirect_to authenticated_root_path
      rescue Stripe::InvalidRequestError => e
        flash[:error] = e.message
        redirect_to authenticated_root_path
      rescue Stripe::RateLimitError => e
        flash[:error] = e.message
        redirect_to authenticated_root_path
      rescue Stripe::AuthenticationError => e
        flash[:error] = e.message
        redirect_to authenticated_root_path
      rescue Stripe::APIConnectionError => e

        flash[:error] = e.message
        redirect_to authenticated_root_path
      rescue Stripe::StripeError => e
        flash[:error] = e.message
        redirect_to authenticated_root_path
      rescue => e
        flash[:error] = "System Error"
        redirect_to authenticated_root_path
      end
      redirect_to customers_path, alert: "No saved card." and return unless @customer.try(:payment_method).present?
    else  
      @user = User.find_by(id: params[:id])
      begin
        @stripe_customer = Stripe::Customer.retrieve(@user.try(:vendor_id))
      rescue Stripe::CardError => e
        flash[:error] = e.message
        redirect_to authenticated_root_path
      rescue Stripe::InvalidRequestError => e
        flash[:error] = e.message
        redirect_to authenticated_root_path
      rescue Stripe::RateLimitError => e
        flash[:error] = e.message
        redirect_to authenticated_root_path
      rescue Stripe::AuthenticationError => e
        flash[:error] = e.message
        redirect_to authenticated_root_path
      rescue Stripe::APIConnectionError => e

        flash[:error] = e.message
        redirect_to authenticated_root_path
      rescue Stripe::StripeError => e
        flash[:error] = e.message
        redirect_to authenticated_root_path
      rescue => e
        flash[:error] = "System Error"
        redirect_to authenticated_root_path
      end
      #redirect_to authenticated_root_path, alert: "No saved card." and return unless @user.try(:payment_method).present?
    end
    # Shipping / recipient shown on the form (and used for the charge) comes from the Stripe Customer
    if @stripe_customer.present?
      # connected_acct_id is nil on the platform (vendor) branch
      @stripe_customer = Payments::CustomerShipping.backfill_from_checkout_history(@stripe_customer, stripe_account: connected_acct_id)
      @shipping = Payments::CustomerShipping.from_customer(@stripe_customer)
    end
  end

  def create_payment
    @customer = Customer.find_by(id: params[:id])
    if @customer.present? && cookies[:transaction_type] == "customer"
      @description = params[:description]
      amount_cents = (BigDecimal(params[:amount]) * 100).to_i
      connected_acct_id = User.find(@customer.user_id).try(:stripe_user_id)
      begin
        if params[:authorize_only].present?
          # --- AUTHORIZE ONLY (manual capture) ---
          res = Payments::OffSessionAuthorize.call(
            customer_id:       @customer.customer_id,
            payment_method_id: @customer.payment_method,
            amount_cents:      amount_cents,
            currency:          "usd",
            idempotency_key:   "auth-#{@customer.id}-#{SecureRandom.uuid}",
            stripe_account:    connected_acct_id,
            description:       @description.blank? ? "Authorization for Customer ##{@customer.id}" : @description,
            force_3ds:         params[:force_3ds].present? ? params[:force_3ds] : nil
          )

          case res.status
          when "requires_capture"
            # Store the PI id somewhere you can retrieve to capture later (e.g., on an Order/Payment model).
            # For demo: show a page with a Capture button.
            redirect_to capture_ui_path(pi_id: res.payment_intent_id, customer_id: @customer.id), notice: "Authorized. Awaiting capture."
          when "requires_action"
            @auth_url = authenticate_payment_url(client_secret: res.client_secret, acct: connected_acct_id)
            render "payments/needs_auth"
          else # failed
            redirect_to create_payment_form_path(@customer), alert: res.message || "Authorization failed."
          end
        else
          # --- INSTANT CHARGE (automatic capture) ---
          res = Payments::OffSessionAuthorize.call(
            customer_id:       @customer.customer_id,
            payment_method_id: @customer.payment_method,
            amount_cents:      amount_cents,
            currency:          "usd",
            idempotency_key:   "charge-#{@customer.id}-#{SecureRandom.uuid}",
            stripe_account:    connected_acct_id,
            description:       @description.blank? ? "Manual charge for Customer ##{@customer.id}" : @description
          )

          case res.status
          when "succeeded"        then redirect_to customers_path, notice: "Charged successfully."
          when "requires_action"  then @auth_url = authenticate_payment_url(client_secret: res.client_secret, acct: connected_acct_id); render "payments/needs_auth"
          when "requires_capture"  then redirect_to capture_ui_path(pi_id: res.payment_intent_id, customer_id: @customer.id), notice: "Authorized. Awaiting capture."
          else                        redirect_to new_payment_method_path(customer_id: @customer.id), alert: "Payment failed. Ask customer to add a new card."
          end
        end
      rescue => e
        redirect_to create_payment_form_path(@customer), alert: e.message
      end
    else  
      @user = User.find_by(id: params[:id])
      @description = params[:description]
      amount_cents = (BigDecimal(params[:amount]) * 100).to_i
      begin
        if params[:authorize_only].present?
          # --- AUTHORIZE ONLY (manual capture) ---
          res = Payments::OffSessionAuthorize.call(
            customer_id:       @user.vendor_id,
            payment_method_id: @user.payment_method,
            amount_cents:      amount_cents,
            currency:          "usd",
            idempotency_key:   "auth-#{@user.id}-#{SecureRandom.uuid}",
            stripe_account:    nil,
            description:       @description.blank? ? "Authorization for Customer ##{@user.id}" : @description,
            force_3ds:         params[:force_3ds].present? ? params[:force_3ds] : nil
          )

          case res.status
          when "requires_capture"
            # Store the PI id somewhere you can retrieve to capture later (e.g., on an Order/Payment model).
            # For demo: show a page with a Capture button.
            redirect_to capture_ui_path(pi_id: res.payment_intent_id, customer_id: @user.id), notice: "Authorized. Awaiting capture."
          when "requires_action"
            @auth_url = authenticate_payment_url(client_secret: res.client_secret, acct: nil)
            render "payments/needs_auth"
          else # failed
            redirect_to create_payment_form_path(@user), alert: res.message || "Authorization failed."
          end
        else
          # --- INSTANT CHARGE (automatic capture) ---
          res = Payments::OffSessionAuthorize.call(
            customer_id:       @user.vendor_id,
            payment_method_id: @user.payment_method,
            amount_cents:      amount_cents,
            currency:          "usd",
            idempotency_key:   "charge-#{@user.id}-#{SecureRandom.uuid}",
            stripe_account:    nil,
            description:       @description.blank? ? "Manual charge for Customer ##{@user.id}" : @description
          )

          case res.status
          when "succeeded"        then redirect_to users_path, notice: "Charged successfully."
          when "requires_action"  then @auth_url = authenticate_payment_url(client_secret: res.client_secret, acct: nil); render "payments/needs_auth"
          when "requires_capture"  then redirect_to capture_ui_path(pi_id: res.payment_intent_id, customer_id: @user.id), notice: "Authorized. Awaiting capture."
          else                        redirect_to new_payment_method_path(customer_id: @user.id), alert: "Payment failed. Ask customer to add a new card."
          end
        end
      rescue => e
        redirect_to create_payment_form_path(@user), alert: e.message
      end
    end
  end

  private

  def require_charge_allowed!
    return if charge_allowed?(params[:id])

    redirect_to (current_user.vendor? ? customers_path : authenticated_root_path), alert: "Customer not found."
  end
end
