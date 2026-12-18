# A one-off payment request a vendor sends to one of their customers; paid on our site (/pay/:token).
class PaymentLink < ApplicationRecord
  has_secure_token
  belongs_to :vendor, class_name: "User", foreign_key: :user_id
  belongs_to :customer

  validates :amount_cents, numericality: { greater_than_or_equal_to: 50 }
  validates :fee_cents, numericality: { greater_than_or_equal_to: 0 }
  validate { errors.add(:fee_cents, "must be less than the amount") if fee_cents.to_i >= amount_cents.to_i }

  def paid?
    status == "paid"
  end
end
