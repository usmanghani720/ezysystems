# Vendor plan subscriptions on the platform account (previously started by Stripe Checkout).
class PlanSubscription
  require "stripe"
  TRIAL_DAYS = 90
  LIVE_STATUSES = %w[trialing active past_due unpaid incomplete].freeze

  # Starts the plan with a 90-day trial on the card just saved. Does nothing if the vendor already has one.
  def self.start(user:, plan:, payment_method_id:, setup_intent_id:)
    existing = Stripe::Subscription.list({ customer: user.vendor_id, status: "all", limit: 10 }).data
                                   .find { |s| LIVE_STATUSES.include?(s.status) }
    return existing if existing

    Stripe::Subscription.create(
      {
        customer: user.vendor_id,
        items: [{ price: plan.stripe_price_id }],
        trial_period_days: TRIAL_DAYS,
        default_payment_method: payment_method_id,
        metadata: { plan_id: plan.id.to_s, amount_cents: plan.amount_cents.to_i.to_s, currency: plan.currency, user_id: user.id.to_s }
      },
      { idempotency_key: "plan-#{user.id}-#{setup_intent_id}" }
    )
  end

  # A changed card is used for the vendor's current plan too.
  def self.use_card(customer_id:, payment_method_id:)
    Stripe::Subscription.list({ customer: customer_id, status: "all", limit: 10 }).data.each do |sub|
      next unless LIVE_STATUSES.include?(sub.status)

      Stripe::Subscription.update(sub.id, { default_payment_method: payment_method_id })
    end
  end
end
