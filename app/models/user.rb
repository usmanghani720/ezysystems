class User < ApplicationRecord
  # Include default devise modules. Others available are:
  # :confirmable, :lockable, :timeoutable, :trackable and :omniauthable
  devise :database_authenticatable, :registerable,
         :recoverable, :rememberable, :validatable,
         :trackable

    # Set for role "customer": the customer record (saved card) this login may pay with.
    has_one :customer_profile, class_name: "Customer", foreign_key: :login_user_id

    # Customers are approved automatically; only vendors wait for an admin.
    before_save { self.approved = true if customer? }

    def admin?
      self.role == "admin"
    end

    def vendor?
      self.role == "vendor"
    end

    def customer?
      self.role == "customer"
    end

    def send_two_factor_authentication_code(code)
      UserMailer.send_otp_code(self, code).deliver_now
    end

    def active_for_authentication?
      super && (customer? || approved?) # customers never need admin approval
    end
  
    def inactive_message
      customer? || approved? ? super : :not_approved
    end

end
