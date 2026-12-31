# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[7.2].define(version: 2026_12_31_080000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "plpgsql"

  create_table "active_admin_comments", force: :cascade do |t|
    t.string "namespace"
    t.text "body"
    t.string "resource_type"
    t.bigint "resource_id"
    t.string "author_type"
    t.bigint "author_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["author_type", "author_id"], name: "index_active_admin_comments_on_author_type_and_author_id"
    t.index ["namespace"], name: "index_active_admin_comments_on_namespace"
    t.index ["resource_type", "resource_id"], name: "index_active_admin_comments_on_resource_type_and_resource_id"
  end

  create_table "admin_users", force: :cascade do |t|
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "reset_password_token"
    t.datetime "reset_password_sent_at", precision: nil
    t.datetime "remember_created_at", precision: nil
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_admin_users_on_email", unique: true
    t.index ["reset_password_token"], name: "index_admin_users_on_reset_password_token", unique: true
  end

  create_table "connected_transactions", force: :cascade do |t|
    t.string "stripe_account_id", null: false
    t.string "payment_intent_id", null: false
    t.string "charge_id"
    t.integer "amount"
    t.string "currency"
    t.string "status"
    t.string "customer_email"
    t.string "payment_method_label"
    t.integer "amount_refunded", default: 0, null: false
    t.boolean "refunded", default: false, null: false
    t.integer "created_at_stripe", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "disputed", default: false, null: false
    t.index ["charge_id"], name: "index_connected_transactions_on_charge_id"
    t.index ["created_at_stripe"], name: "index_connected_transactions_on_created_at_stripe"
    t.index ["payment_intent_id"], name: "index_connected_transactions_on_payment_intent_id", unique: true
    t.index ["stripe_account_id", "created_at_stripe"], name: "idx_on_stripe_account_id_created_at_stripe_fb867a6413"
  end

  create_table "customers", force: :cascade do |t|
    t.string "name"
    t.string "phone"
    t.string "email"
    t.string "customer_id"
    t.integer "user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "payment_method"
    t.string "line1"
    t.string "line2"
    t.string "city"
    t.string "state"
    t.string "postal_code"
    t.string "country"
    t.string "customer_card_url"
    t.string "last4"
    t.string "brand"
    t.string "last_payment_id"
    t.float "last_payment_amount"
    t.string "last_payment_currency"
    t.string "last_payment_date"
    t.string "note"
    t.bigint "login_user_id"
    t.string "invite_token"
    t.string "sepa_payment_method"
    t.string "sepa_last4"
    t.string "sepa_country"
    t.index ["invite_token"], name: "index_customers_on_invite_token", unique: true
    t.index ["login_user_id"], name: "index_customers_on_login_user_id", unique: true
  end

  create_table "intents", force: :cascade do |t|
    t.integer "invoice_id"
    t.string "payment_intent_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "invoices", force: :cascade do |t|
    t.string "account_id"
    t.string "unique_id"
    t.string "invoice_url"
    t.string "description"
    t.float "amount"
    t.string "email"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "name"
    t.string "currency"
    t.integer "user_id"
    t.string "status"
    t.string "city"
    t.string "state"
    t.string "country"
    t.string "line1"
    t.string "line2"
    t.string "postal_code"
    t.string "phone"
    t.string "tax_type"
    t.string "tax_value"
    t.float "percentage"
    t.string "payment_intent_id"
    t.string "customer_id"
    t.string "stripe_invoice_id"
  end

  create_table "payment_links", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "customer_id", null: false
    t.string "token", null: false
    t.string "name"
    t.text "description"
    t.integer "amount_cents", null: false
    t.string "currency", default: "usd", null: false
    t.integer "fee_cents", default: 0, null: false
    t.string "status", default: "open", null: false
    t.string "payment_intent_id"
    t.datetime "paid_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["customer_id"], name: "index_payment_links_on_customer_id"
    t.index ["token"], name: "index_payment_links_on_token", unique: true
    t.index ["user_id"], name: "index_payment_links_on_user_id"
  end

  create_table "payouts", force: :cascade do |t|
    t.float "amount"
    t.integer "user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "plans", force: :cascade do |t|
    t.string "name", null: false
    t.float "amount_cents", null: false
    t.string "currency", default: "usd", null: false
    t.string "stripe_product_id", null: false
    t.string "stripe_price_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["amount_cents", "currency"], name: "index_plans_on_amount_cents_and_currency", unique: true
    t.index ["stripe_price_id"], name: "index_plans_on_stripe_price_id", unique: true
  end

  create_table "users", force: :cascade do |t|
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "reset_password_token"
    t.datetime "reset_password_sent_at", precision: nil
    t.datetime "remember_created_at", precision: nil
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "stripe_user_id"
    t.string "role"
    t.string "otp_code"
    t.string "name"
    t.string "account_type"
    t.boolean "transfer"
    t.boolean "payout"
    t.boolean "charges"
    t.string "stripe_email"
    t.integer "sign_in_count", default: 0, null: false
    t.datetime "current_sign_in_at", precision: nil
    t.datetime "last_sign_in_at", precision: nil
    t.string "current_sign_in_ip"
    t.string "last_sign_in_ip"
    t.string "country"
    t.boolean "approved"
    t.boolean "monthly_charged"
    t.boolean "require_3ds", default: false, null: false
    t.string "unique_code"
    t.integer "referral_id"
    t.string "payment_method"
    t.string "last4"
    t.string "brand"
    t.string "vendor_id"
    t.boolean "advanced_fraud_signal", default: false, null: false
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
  end
end
