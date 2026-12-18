# /plan/card - a new vendor saves their card on our site and their plan's 90-day trial starts.
# New vendors cannot log in until an admin approves them, so this page works only in the browser
# that just signed up (the vendor id is kept in that browser's session by RegistrationsController).
class PlanSignupsController < ApplicationController
  require "stripe"
  Stripe.api_key = ENV["STRIPE_SECRET_KEY"]

  protect_from_forgery with: :exception
  before_action :load_signup
  limit_card_attempts only: :intent

  def show; end

  def intent
    if @user.vendor_id.blank?
      cus = Stripe::Customer.create({ email: @user.email, name: @user.name.presence }.compact)
      @user.update!(vendor_id: cus.id)
    end
    if card_submitted?
      return render_card_result(Payments::OnSiteCard.setup(
        params: params, customer_id: @user.vendor_id, return_url: plan_card_complete_url,
        metadata: { source: "plan_signup", user_id: @user.id, plan_id: @plan.id }
      ))
    end
    si = Payments::CardSetup.create_intent(
      customer_id: @user.vendor_id, shipping: params[:shipping],
      metadata: { source: "plan_signup", user_id: @user.id, plan_id: @plan.id }
    )
    render json: { client_secret: si.client_secret }
  rescue Stripe::StripeError => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  def complete
    res = Payments::CardSetup.complete(setup_intent_id: params[:setup_intent], customer_id: @user.vendor_id)
    return redirect_to(plan_card_path, alert: res.message) unless res.ok

    @user.update!(Payments::CardSetup.card_fields(res.payment_method))
    PlanSubscription.start(user: @user, plan: @plan, payment_method_id: res.payment_method.id, setup_intent_id: params[:setup_intent].to_s)
    session.delete(:plan_signup)
    render :done
  rescue Stripe::StripeError => e
    redirect_to plan_card_path, alert: e.message
  end

  private

  def load_signup
    data  = session[:plan_signup] || {}
    @user = User.find_by(id: data["user_id"], role: "vendor")
    @plan = Plan.find_by(amount_cents: data["amount_cents"].to_i, currency: ENV["CURRENCY"].presence || "usd")
    return if @user && @plan

    message = "Your sign-up has expired. Please log in, or sign up again from the pricing page."
    request.format.json? ? render(json: { error: message }, status: :unprocessable_entity) : redirect_to(new_user_session_path, alert: message)
  end
end
