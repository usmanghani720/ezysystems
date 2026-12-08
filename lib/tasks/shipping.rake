# Copy the shipping address each existing customer entered in Checkout onto their Stripe Customer.
#
#   bin/rails shipping:backfill            # only customers not synced yet
#   FORCE=1 bin/rails shipping:backfill    # re-check everyone
namespace :shipping do
  desc "Backfill Stripe Customer shipping from past Checkout Sessions"
  task backfill: :environment do
    force = ENV["FORCE"].present?
    done = skipped = failed = 0

    Customer.where.not(customer_id: [nil, ""]).find_each do |customer|
      acct = User.find_by(id: customer.user_id)&.stripe_user_id
      if acct.blank?
        puts "skip  ##{customer.id} #{customer.email}: vendor has no connected account"
        skipped += 1
        next
      end

      begin
        cust     = Stripe::Customer.retrieve(customer.customer_id, { stripe_account: acct })
        cust     = Payments::CustomerShipping.backfill_from_checkout_history(cust, stripe_account: acct, force: force)
        shipping = Payments::CustomerShipping.from_customer(cust)
        source   = cust["metadata"] && cust["metadata"]["shipping_source"]
        puts "ok    ##{customer.id} #{customer.email}: #{source || '-'} -> #{shipping ? "#{shipping[:name]}, #{shipping[:address].values.join(', ')}" : 'no address'}"
        done += 1
      rescue Stripe::StripeError => e
        puts "FAIL  ##{customer.id} #{customer.email}: #{e.message}"
        failed += 1
      end
    end

    puts "\nDone: #{done} processed, #{skipped} skipped, #{failed} failed"
  end
end
