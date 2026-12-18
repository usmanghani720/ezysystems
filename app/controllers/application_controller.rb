class ApplicationController < ActionController::Base
    skip_before_action :verify_authenticity_token
    before_action :configure_permitted_parameters, if: :devise_controller?

    def configure_permitted_parameters
        devise_parameter_sanitizer.permit(:sign_up, keys: [:name, :country])
        devise_parameter_sanitizer.permit(:account_update, keys: [:name, :country]) # if you want to allow name to be updated
    end

    # Too many card attempts from one login (or address) in a short time is the pattern of card testing.
    def self.limit_card_attempts(only:)
        rate_limit to: 10, within: 10.minutes, only: only,
                   by: -> { current_user&.id || request.remote_ip },
                   with: -> { render json: { error: "Too many attempts. Please wait a few minutes and try again." }, status: :too_many_requests }
    end

    # Card entered on our page: a payment method from Stripe's card line, or our own fields (CARD_FIELDS=own)
    def card_submitted?
        Payments::OnSiteCard.submitted?(params)
    end
    private :card_submitted?

    def render_card_result(result)
        if result.error
            render json: { error: result.error }, status: :unprocessable_entity
        else
            render json: result.to_h.compact
        end
    end
    private :render_card_result

    # Full link on the public site (WEBSITE_URL), for links vendors copy and send to customers.
    def site_url(path)
        "#{ENV['WEBSITE_URL'].presence&.chomp('/') || request.base_url}#{path}"
    end
    private :site_url
    helper_method :site_url

    # For pages a vendor sends to a customer (invite, payment link, invoice). Someone signed out is sent to
    # sign up (as a customer of this vendor) or log in, then comes back to the same page.
    def sign_in_as_customer_of!(vendor)
        return true if user_signed_in?

        store_location_for(:user, request.fullpath)
        session[:signup_vendor_id] = vendor&.id
        redirect_to new_user_registration_path, notice: "Create an account, or log in if you already have one, to continue."
        false
    end
    private :sign_in_as_customer_of!

    # The vendor's customer record must be (or become) the signed-in customer's own.
    def claim_customer!(customer)
        return true if customer&.claim_for(current_user)

        redirect_to authenticated_root_path,
                    alert: "This link was sent to a different account. Log in with the account it was sent to, or ask the vendor for a new link."
        false
    end
    private :claim_customer!

		def after_sign_in_path_for(resource_or_scope)
			stored_location_for(resource_or_scope) || super
		end
end

