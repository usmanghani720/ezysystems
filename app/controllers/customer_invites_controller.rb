# /invite/:token - the private link a vendor sends so a card can be added to one of their customers.
# Anyone who has the link can add or replace that customer's card, logged in or not; the link is the key.
class CustomerInvitesController < ApplicationController
  require "stripe"
  Stripe.api_key = ENV["STRIPE_SECRET_KEY"]

  protect_from_forgery with: :exception
  before_action :load_customer
  limit_card_attempts only: :intent

  def show
    @address_defaults = Payments::CustomerShipping.address_defaults(
      name: @customer.name, line1: @customer.line1, line2: @customer.line2, city: @customer.city,
      state: @customer.state, postal_code: @customer.postal_code, country: @customer.country
    )
  end

  def intent
    # The customer's note is saved with the card (in "saved", after the bank has confirmed if it asks)
    session[note_key] = params[:note].to_s.strip.first(1000) if params.key?(:note)
    if card_submitted?
      return render_card_result(Payments::OnSiteCard.setup(
        params: params, customer_id: @customer.customer_id, stripe_account: @acct,
        return_url: customer_invite_saved_url(params[:token]), metadata: { source: "card_link", customer_record_id: @customer.id }
      ))
    end
    si = Payments::CardSetup.create_intent(
      customer_id: @customer.customer_id, stripe_account: @acct, shipping: params[:shipping],
      metadata: { source: "card_link", customer_record_id: @customer.id }
    )
    render json: { client_secret: si.client_secret }
  rescue Stripe::StripeError => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  def saved
    res = Payments::CardSetup.complete(setup_intent_id: params[:setup_intent], customer_id: @customer.customer_id, stripe_account: @acct)
    return redirect_to(customer_invite_path(params[:token]), alert: res.message) unless res.ok

    @customer.update!(Payments::CardSetup.card_fields(res.payment_method).merge(customer_card_url: nil))
    @customer.update!(note: session.delete(note_key)) if session.key?(note_key)
    redirect_to customer_invite_done_path(params[:token])
  rescue Stripe::StripeError => e
    redirect_to customer_invite_path(params[:token]), alert: e.message
  end

  # The "Card saved" page: shows the saved card and lets the vendor or the customer add or change the note.
  def done
    render :saved
  end

  def note
    @customer.update!(note: params[:note].to_s.strip.first(1000))
    redirect_to customer_invite_done_path(params[:token]), notice: "Note saved."
  end

  private

  # The customer's note is shared: whoever uses the card link (customer or vendor) sees and updates it.
  # This is the vendor, or an admin, looking at the page.
  def vendor_view?
    user_signed_in? && (current_user.admin? || current_user.id == @customer.user_id)
  end
  helper_method :vendor_view?

  def note_key
    "card_note_#{@customer.id}"
  end

  def load_customer
    @customer = Customer.find_by(invite_token: params[:token].to_s) if params[:token].present?
    @vendor   = @customer&.vendor
    @acct     = @vendor.stripe_user_id.presence if @vendor&.approved?
    return if @customer&.customer_id.present? && @acct.present?

    message = @customer ? "This business is not accepting cards right now." : "This link is not valid. Please ask for a new one."
    if request.format.json?
      render json: { error: message }, status: :unprocessable_entity
    else
      @message = message
      render :unavailable, status: (@customer ? :ok : :not_found)
    end
  end
end
