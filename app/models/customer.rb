class Customer < ApplicationRecord
  # user_id is the vendor who owns this customer; login_user_id is the customer's own sign-in.
  belongs_to :vendor, class_name: "User", foreign_key: :user_id, optional: true
  belongs_to :login_user, class_name: "User", optional: true
end
