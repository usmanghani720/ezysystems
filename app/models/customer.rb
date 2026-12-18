class Customer < ApplicationRecord
  # user_id is the vendor who owns this customer; login_user_id is the customer's own sign-in.
  belongs_to :vendor, class_name: "User", foreign_key: :user_id, optional: true
  belongs_to :login_user, class_name: "User", optional: true
  has_many :payment_links

  # Private link the vendor sends: the customer signs up or logs in, and this record becomes theirs.
  has_secure_token :invite_token

  # Customers created before invite links existed get a token the first time it is needed.
  def invite_token!
    regenerate_invite_token if invite_token.blank?
    invite_token
  end

  # Connect this record to a customer login. Allowed when it is already theirs, or when it has no login yet
  # and the login has no other customer record and belongs to no other vendor. Returns true when it is theirs.
  def claim_for(user)
    return login_user_id == user.id if login_user_id.present?
    return false unless user&.customer?
    return false if Customer.exists?(login_user_id: user.id)
    return false if user.referral_id.present? && user.referral_id != user_id

    transaction do
      update!(login_user_id: user.id)
      user.update!(referral_id: user_id)
    end
    true
  rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
    false
  end
end
