namespace :sepa do
  # New vendors are asked for automatically; run this once for the vendors who joined before SEPA was added.
  desc "Ask Stripe to switch on SEPA Direct Debit for every connected vendor"
  task request_for_vendors: :environment do
    Stripe.api_key = ENV["STRIPE_SECRET_KEY"]
    User.where(role: "vendor").where.not(stripe_user_id: [nil, ""]).find_each do |vendor|
      status = Payments::SepaDebit.request_capability(vendor.stripe_user_id)
      puts "#{vendor.email} (#{vendor.stripe_user_id}): #{status || 'refused by Stripe, see the log'}"
    end
  end
end
