class AddSepaDebit < ActiveRecord::Migration[7.2]
  def change
    # The customer's saved bank account. Kept apart from payment_method, which vendors charge as a card.
    add_column :customers, :sepa_payment_method, :string
    add_column :customers, :sepa_last4, :string
    add_column :customers, :sepa_country, :string

    # A SEPA payment the customer's bank took back (Stripe calls this a dispute).
    add_column :connected_transactions, :disputed, :boolean, default: false, null: false
  end
end
