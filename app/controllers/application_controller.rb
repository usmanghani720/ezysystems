class ApplicationController < ActionController::Base
    skip_before_action :verify_authenticity_token
    before_action :configure_permitted_parameters, if: :devise_controller?

    def configure_permitted_parameters
        devise_parameter_sanitizer.permit(:sign_up, keys: [:name, :country])
        devise_parameter_sanitizer.permit(:account_update, keys: [:name, :country]) # if you want to allow name to be updated
    end

    # Who may charge the saved card behind params id: vendors only their own customers, admins anyone.
    # The transaction_type cookie (editable in the browser) picks customer or vendor, so vendors are pinned to "customer".
    def charge_allowed?(id)
        return true if current_user.admin?
        return false unless current_user.vendor?

        cookies[:transaction_type] = "customer"
        Customer.exists?(id: id, user_id: current_user.id)
    end
    private :charge_allowed?

		def after_sign_in_path_for(resource_or_scope)
			stored_location_for(resource_or_scope) || super
		end
end

