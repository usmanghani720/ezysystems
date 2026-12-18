# /account/card - a vendor saves or changes the card for their plan (platform account), on our site.
class AccountCardsController < ApplicationController
  require "stripe"
  Stripe.api_key = ENV["STRIPE_SECRET_KEY"]

  protect_from_forgery with: :exception
  before_action :authenticate_user!
  before_action { redirect_to authenticated_root_path, alert: "This page is only for vendors." unless current_user.vendor? }
  limit_card_attempts only: :intent

  def show; end

  def intent
    if current_user.vendor_id.blank?
      cus = Stripe::Customer.create({ email: current_user.email, name: current_user.name.presence }.compact)
      current_user.update!(vendor_id: cus.id)
    end
    if card_submitted?
      return render_card_result(Payments::OnSiteCard.setup(
        params: params, customer_id: current_user.vendor_id, return_url: account_card_saved_url,
        metadata: { source: "vendor_card", user_id: current_user.id }
      ))
    end
    si = Payments::CardSetup.create_intent(customer_id: current_user.vendor_id, metadata: { source: "vendor_card", user_id: current_user.id })
    render json: { client_secret: si.client_secret }
  rescue Stripe::StripeError => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  def saved
    res = Payments::CardSetup.complete(setup_intent_id: params[:setup_intent], customer_id: current_user.vendor_id)
    return redirect_to(account_card_path, alert: res.message) unless res.ok

    current_user.update!(Payments::CardSetup.card_fields(res.payment_method))
    PlanSubscription.use_card(customer_id: current_user.vendor_id, payment_method_id: res.payment_method.id)
    redirect_to authenticated_root_path, notice: "Your card has been saved."
  rescue Stripe::StripeError => e
    redirect_to account_card_path, alert: e.message
  end
end
