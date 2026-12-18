# On-site card entry (replaces Stripe Checkout):
#   customers.invite_token  - private link a vendor sends so the customer can sign up / log in and add their card
#   payment_links           - one-off payment requests (amount, platform fee), paid on our site
#   invoices.stripe_invoice_id - lets the customer pay the Stripe invoice on our site
class AddOnSiteCardEntry < ActiveRecord::Migration[7.2]
  def change
    add_column :customers, :invite_token, :string
    add_index  :customers, :invite_token, unique: true

    create_table :payment_links do |t|
      t.bigint   :user_id, null: false      # vendor
      t.bigint   :customer_id, null: false  # customers.id
      t.string   :token, null: false
      t.string   :name
      t.text     :description
      t.integer  :amount_cents, null: false
      t.string   :currency, null: false, default: "usd"
      t.integer  :fee_cents, null: false, default: 0
      t.string   :status, null: false, default: "open"
      t.string   :payment_intent_id
      t.datetime :paid_at
      t.timestamps
    end
    add_index :payment_links, :token, unique: true
    add_index :payment_links, :customer_id
    add_index :payment_links, :user_id

    add_column :invoices, :stripe_invoice_id, :string
  end
end
