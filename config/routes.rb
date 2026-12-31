Rails.application.routes.draw do
  devise_for :admin_users, ActiveAdmin::Devise.config
  devise_for :users, controllers: { sessions: 'sessions', registrations: 'registrations' }
  ActiveAdmin.routes(self)
  resources :payments, only: [:new, :create]
  get 'payments/new'
  get 'users', to: 'payments#all_users', as: 'users'
  get 'customers', to: 'payments#customers', as: 'customers'
  get 'new_customer', to: 'payments#new_customer', as: 'new_customer'
  post 'create_customer', to: 'payments#create_customer', as: 'create_customer'
  get 'payment/create_express_account', to: 'payments#create_express_account', as: 'create_express_account' 
  get 'payment/create_standard_account', to: 'payments#create_standard_account', as: 'create_standard_account' 
  get 'invoice', to: 'payments#invoice', as: 'invoice' 
  get 'success', to: 'payments#success', as: 'success' 
  get 'cancel', to: 'payments#cancel', as: 'cancel' 
  get 'invoices', to: 'payments#invoices', as: 'invoices' 
  post 'create_payment_link', to: 'payments#create_payment_link', as: 'create_payment_link' 
  get 'charge/:id', to: 'charges#new', as: 'charge'
  get 'response', to: 'charges#response', as: 'response'
  post 'handle_payment_methods', to: 'charges#handle_payment_methods'
  get 'handle_payment_methods_confirm', to: 'charges#handle_payment_methods_confirm'
  post 'payment/create_payout', to: 'payments#create_payout', as: 'create_payout' 
  get 'payment/payouts', to: 'payments#payouts', as: 'payouts' 
  get 'payout', to: 'payments#payout', as: 'payout'
  get 'customer_creation_success', to: 'payments#customer_creation_success', as: 'customer_creation_success'
  post 'payment/create_small_payout', to: 'payments#create_small_payout', as: 'create_small_payout' 
  post 'payment/update_user_status', to: 'payments#update_user_status', as: 'update_user_status' 
  post 'payment/update_user_3d', to: 'payments#update_user_3d', as: 'update_user_3d' 
  post 'payment/remove_customer', to: 'payments#remove_customer', as: 'remove_customer' 
  post 'payment/remove_user', to: 'payments#remove_user', as: 'remove_user' 
  post "payment/update_advanced_fraud_signal", to: "payments#update_advanced_fraud_signal"

  get "/stripe_checkout", to: "checkout#create"

  get 'balance/:id', to: 'payments#balance', as: 'balance'
  post 'set_minimum_balance', to: 'payments#set_minimum_balance', as: 'set_minimum_balance' 

  get 'new_payment_link', to: 'payments#new_payment_link', as: 'new_payment_link'
  post 'create_custom_payment_link', to: 'payments#create_custom_payment_link', as: 'create_custom_payment_link' 
  # Amount form + charge
  get  "/create_payment/:id", to: "customers#create_payment_form",  as: :create_payment_form
  post "/create_payment/:id", to: "customers#create_payment",       as: :create_payment

  # SCA auth page (you'll email/share this link with the customer when needed)
  get  "/payments/authenticate", to: "payments#authenticate",       as: :authenticate_payment

  # Update/Add card via Checkout (mode: setup)
  get  "/payment_methods/new",     to: "payment_methods#new",       as: :new_payment_method
  get  "/payment_methods/success", to: "payment_methods#success",   as: :payment_method_success

  get  "/capture_ui",          to: "payments#capture_ui",  as: :capture_ui
  post "/capture_payment_intent", to: "payments#capture",  as: :capture_payment_intent

  post "/stripe/webhooks", to: "stripe_webhooks#receive"
  post "/add_note", to: "payments#add_note"

  resources :charges, only: [:create]

  get  "/contact",          to: "home#contact",  as: :contact
  get "/privacy", to: "home#privacy", as: :privacy
  get "/terms", to: "home#terms", as: :terms
  get "/pricing", to: "home#pricing", as: :pricing
  get "/custom_portal", to: "home#custom_portal", as: :custom_portal
  get "/customer_messaging", to: "home#customer_messaging", as: :customer_messaging
  get "/marketing_tools", to: "home#marketing_tools", as: :marketing_tools
  get "/marketing_messaging", to: "home#marketing_messaging", as: :marketing_messaging
  get "/payment", to: "home#payment", as: :payment
  get "/invoicing", to: "home#invoicing", as: :invoicing
  get "/expenses", to: "home#expenses", as: :expenses
  get "/bookkeeping", to: "home#bookkeeping", as: :bookkeeping
  get "/customer_management", to: "home#customer_management", as: :customer_management
  get "/jobs", to: "home#jobs", as: :jobs
  get "/assignment_scheduling", to: "home#assignment_scheduling", as: :assignment_scheduling
  get "/job_records", to: "home#job_records", as: :job_records
  get "/professional_window_cleaner_software", to: "home#professional_window_cleaner_software", as: :professional_window_cleaner_software
  get "/bin_cleaning_software", to: "home#bin_cleaning_software", as: :bin_cleaning_software
  get "/carpet_cleaning_software", to: "home#carpet_cleaning_software", as: :carpet_cleaning_software
  get "/exterior_cleaning", to: "home#exterior_cleaning", as: :exterior_cleaning
  get "/cleaning_housekeeping_maid_service_software", to: "home#cleaning_housekeeping_maid_service_software", as: :cleaning_housekeeping_maid_service_software
  get "/mobile_cleaning_services", to: "home#mobile_cleaning_services", as: :mobile_cleaning_services
  get "/other_services", to: "home#other_services", as: :other_services
  get "/blog", to: "home#blog", as: :blog
  # get 'create_payment/:id', to: 'payments#create_payment', as: 'create_payment'
  # post 'make_payment/:id', to: 'payments#make_payment', as: 'make_payment'
  
  resources :charges, only: [:new, :create]
  resources :stripe, only: [:new]
  get "stripe/connect", to: "stripe#connect", as: :stripe_connect
  get "/checkout/:id", to: "payments#checkout_url"
  get "/stripe_invoice/:id", to: "invoice_payments#show", as: :invoice_payment
  get "/redirect_checkout/:id", to: "payments#redirect_checkout"

  post "/saved_card_intents", to: "payments#create_saved_card_intent"

  get "/connected/payments", to: "connected_payments#index", as: :connected_payments

  resources :connected_payments, only: [:index] do
    post :refund, on: :member
  end

  # Customer dashboard: a signed-in customer pays with their own saved card
  get  "/my/dashboard",         to: "customer_portal#index",            as: :customer_portal
  get  "/my/card",              to: "customer_portal#card",             as: :customer_portal_card
  get  "/my/card/saved",        to: "customer_portal#card_saved",       as: :customer_portal_card_saved
  post "/my/payments",          to: "customer_portal#create_payment",   as: :customer_portal_payments
  get  "/my/payments/complete", to: "customer_portal#payment_complete", as: :customer_portal_payment_complete
  post "/my/payments/:id/capture", to: "customer_portal#capture_payment", as: :customer_portal_capture
  post "/my/note",              to: "customer_portal#note",             as: :customer_portal_note

  # Customer dashboard: pay from a bank account (SEPA Direct Debit)
  get  "/my/sepa",              to: "customer_portal#sepa",             as: :customer_portal_sepa
  post "/my/sepa/intent",       to: "customer_portal#sepa_intent",      as: :customer_portal_sepa_intent
  get  "/my/sepa/saved",        to: "customer_portal#sepa_saved",       as: :customer_portal_sepa_saved
  post "/my/sepa/payments",     to: "customer_portal#sepa_payment",     as: :customer_portal_sepa_payments

  # Vendor: payments authorized but not captured yet
  get  "/held_payments",             to: "held_payments#index",   as: :held_payments
  post "/held_payments/:id/capture", to: "held_payments#capture", as: :capture_held_payment
  post "/held_payments/:id/release", to: "held_payments#release", as: :release_held_payment

  # On-site card entry (replaces Stripe Checkout)
  post "/my/card/intent",           to: "customer_portal#card_intent",  as: :customer_portal_card_intent
  get  "/invite/:token",            to: "customer_invites#show",        as: :customer_invite
  post "/invite/:token/intent",     to: "customer_invites#intent",      as: :customer_invite_intent
  get  "/invite/:token/saved",      to: "customer_invites#saved",       as: :customer_invite_saved
  get  "/invite/:token/done",       to: "customer_invites#done",        as: :customer_invite_done
  post "/invite/:token/note",       to: "customer_invites#note",        as: :customer_invite_note
  get  "/pay/:token",               to: "payment_links#show",           as: :payment_link
  post "/pay/:token/intent",        to: "payment_links#intent",         as: :payment_link_intent
  get  "/pay/:token/complete",      to: "payment_links#complete",       as: :payment_link_complete
  get  "/stripe_invoice/:id/complete", to: "invoice_payments#complete", as: :invoice_payment_complete
  post "/stripe_invoice/:id/pay",   to: "invoice_payments#pay",         as: :invoice_payment_pay
  get  "/account/card",             to: "account_cards#show",           as: :account_card
  post "/account/card/intent",      to: "account_cards#intent",         as: :account_card_intent
  get  "/account/card/saved",       to: "account_cards#saved",          as: :account_card_saved
  get  "/plan/card",                to: "plan_signups#show",            as: :plan_card
  post "/plan/card/intent",         to: "plan_signups#intent",          as: :plan_card_intent
  get  "/plan/card/complete",       to: "plan_signups#complete",        as: :plan_card_complete

  # Maintenance fallback route for all unmatched paths
  match "*unmatched", to: "home#maintenance", via: :all

  authenticated :user do
    root to: "payments#new", as: :authenticated_root
  end

  unauthenticated do
    root to: "home#index", as: :unauthenticated_root
  end
end