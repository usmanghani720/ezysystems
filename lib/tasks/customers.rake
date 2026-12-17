# Connect customers who signed up BEFORE the customer dashboard existed to their saved-card record.
# New sign-ups are connected automatically.
#
#   bin/rails customers:link_logins            # only prints what it would connect
#   APPLY=1 bin/rails customers:link_logins    # saves it
#
# Matches on the same vendor + same email. Sign-up emails are not verified, so read the list
# before using APPLY=1: a connected login can pay with that saved card.
namespace :customers do
  desc "Connect existing customer logins to their customer record (dry run unless APPLY=1)"
  task link_logins: :environment do
    apply = ENV["APPLY"] == "1"

    User.where(role: "customer").where.not(referral_id: nil).find_each do |user|
      next if user.customer_profile.present?

      matches = Customer.where(user_id: user.referral_id, login_user_id: nil)
                        .where.not(customer_id: [nil, ""])
                        .where("LOWER(email) = ?", user.email.downcase).to_a
      if matches.size == 1
        matches.first.update!(login_user_id: user.id) if apply
        puts "#{apply ? 'linked' : 'would link'}  login ##{user.id} #{user.email} -> customer ##{matches.first.id} #{matches.first.name} (#{matches.first.brand} #{matches.first.last4})"
      else
        puts "skipped  login ##{user.id} #{user.email}: #{matches.size} matching customers"
      end
    end

    puts "\nDry run. Nothing was saved. Run with APPLY=1 to save." unless apply
  end
end
