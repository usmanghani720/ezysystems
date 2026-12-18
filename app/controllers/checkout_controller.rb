# app/controllers/checkout_controller.rb
class CheckoutController < ApplicationController
    protect_from_forgery with: :exception
  
    # Plan sign-up now happens on our site; the vendor being signed up is kept in the session.
    def create
      redirect_to plan_card_path
    end
  end
  