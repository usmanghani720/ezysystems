module ApplicationHelper

  Stripe.api_key = ENV["STRIPE_SECRET_KEY"]
  require "stripe"

  def format_stripe_address(addr)
    return "" if addr.blank?

    # Works for Stripe objects and plain Hashes (string or symbol keys); missing keys are skipped.
    parts = %w[line1 line2 city state postal_code country].map do |k|
      addr[k] || (addr.is_a?(Hash) ? addr[k.to_sym] : (addr.respond_to?(k) ? addr.public_send(k) : nil))
    end

    parts.compact_blank.join(", ")
  end

  # Optional: map ISO country code to a nicer label without extra gems
  def country_name(code)
    return code if code.blank?
    mapping = {
      "US" => "United States",
      "AU" => "Australia",
      "SG" => "Singapore",
      "ID" => "Indonesia",
      "CA" => "Canada",
      # add more if you want; otherwise just return the code
    }
    mapping[code.upcase] || code.upcase
  end

  def last_successful_payment_intent(customer_id, connected_account_id)
    intents = Stripe::PaymentIntent.list(
      {
        customer: customer_id,
        limit: 10 # small buffer, in case some are not succeeded
      },
      {
        stripe_account: connected_account_id
      }
    )
    # Pick the most recent with status == 'succeeded'
    intents.data.find { |pi| pi.status == 'succeeded' }
  end

  # A SEPA payment the bank refused days later. (An unfinished card payment has the same status, but no SEPA charge.)
  def failed_sepa_payment?(pi)
    pi.status == "requires_payment_method" && Payments::SepaDebit.label(pi.latest_charge).present?
  end

  def format_amount(amount, currency)
    "#{(amount / 100.0).round(2)} #{currency.upcase}"
  end

  def stripe_supported_countries
    [
      ['United States', 'US'],
      ['Australia', 'AU'],
      ['Singapore', 'SG'],
      ['Indonesia', 'ID'],
      ['Canada', 'CA'],
      ['United Kingdom', 'GB'],
      ['Austria', 'AT'],
      ['Belgium', 'BE'],
      ['Brazil', 'BR'],
      ['Denmark', 'DK'],
      ['Finland', 'FI'],
      ['France', 'FR'],
      ['Germany', 'DE'],
      ['Hong Kong', 'HK'],
      ['India', 'IN'],
      ['Ireland', 'IE'],
      ['Italy', 'IT'],
      ['Japan', 'JP'],
      ['Luxembourg', 'LU'],
      ['Mexico', 'MX'],
      ['New Zealand', 'NZ'],
      ['Norway', 'NO'],
      ['Portugal', 'PT'],
      ['Spain', 'ES'],
      ['Sweden', 'SE'],
      ['Switzerland', 'CH'],
      ['Netherlands', 'NL'],
      # Add or update according to Stripe docs: https://stripe.com/docs/connect/supported-countries
    ]
  end

  def money_symbols
    {
      'usd' => '$',
      'eur' => '€',
      'gbp' => '£',
      'aed' => 'د.إ'
    }
  end

  def stripe_express_button_link(user)
    @code = rand(8 ** 8)
    user.update(account_type: 'express', role: 'vendor', unique_code: @code)
    begin
      @data = {}
      @data[:individual] = {}
      @data[:individual][:email] = user.email
      @data[:business_type] = "individual"
      connected_account = Stripe::Account.create({
        type: 'express',
        email: user.email,
        country: user.country.present? ? user.country : 'US',
        business_type: @data[:business_type],
        individual: @data[:individual],
        requested_capabilities: ['card_payments', 'transfers']
      })
      user.update(stripe_user_id: connected_account.id)
      Payments::SepaDebit.request_capability(connected_account.id)
      account_link = Stripe::AccountLink.create({
        account: connected_account.id,
        refresh_url: authenticated_root_url,  # URL to redirect when the user needs to refresh
        return_url: "#{authenticated_root_url}?id=#{connected_account.id}",
        type: 'account_onboarding',  # Type of link (could also be 'account_update' if updating)
      })

      return account_link.url
    rescue Stripe::StripeError => e
      flash[:alert] = "Error creating Stripe account: #{e.message}"
      return authenticated_root_path
    end
  end

  def stripe_standard_button_link(user)
    user.update(account_type: 'standard')
    stripe_url = "https://connect.stripe.com/oauth/authorize"
    response_type = "code"
    redirect_uri = stripe_connect_url
    client_id = ENV["STRIPE_CLIENT_ID"]
    scope = "read_write"
  
    return "#{stripe_url}?response_type=#{response_type}&redirect_uri=#{redirect_uri}&client_id=#{client_id}&scope=#{scope}&locale=en"
  end

end