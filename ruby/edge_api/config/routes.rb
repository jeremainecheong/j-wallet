# frozen_string_literal: true

Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check

  # Merchant REST API, authenticated with secret API keys (V1::BaseController).
  namespace :v1 do
    resources :refunds, only: %i[show]
    resources :orders, only: %i[index show create] do
      member do
        post :confirm
        post :capture
        post :void
        get :card_payment
        get :receipt
      end
      resources :refunds, only: %i[index create]
    end
    resources :payment_links, only: %i[index show create]
    post "payment_links/:id", to: "payment_links#update", as: nil
    resources :subscription_plans, only: %i[index show create]
    post "subscription_plans/:id", to: "subscription_plans#update", as: nil
    resources :subscriptions, only: %i[index show] do
      member do
        get :payments
        get :uses
        post :use
        post :cancel
        post :pause
        post :resume
      end
    end
    resources :invoices, only: %i[index show create] do
      member do
        post :send, action: :deliver
        post :cancel
        post :remind
        post :payments, action: :record_payment
        post "payments/:payment_id/remove", action: :remove_payment
        post :discard
      end
    end
    post "invoices/:id", to: "invoices#update", as: nil
    resource :account, only: %i[show] do
      post :onboarding_link
    end
    resource :balance, only: %i[show], controller: :balance
    resources :holds, only: %i[index]
    resources :payouts, only: %i[index show] do
      get :transactions, on: :member
    end
    resources :disputes, only: %i[index show]
    post "disputes/:id", to: "disputes#update", as: nil
    post "disputes/:id/close", to: "disputes#close", as: :close_dispute
    resources :webhook_endpoints, only: %i[index show create] do
      member do
        post :disable
        post :resend
        post :resend_failed
        post :test
        get :deliveries
        get "deliveries/:event_id", action: :delivery, as: :delivery
      end
    end
    match "*path", to: "unknown_routes#show", via: :all, as: nil
  end

  # The till at a shop's counter (Till::BaseController). Session tokens only.
  scope "/till", module: :till, as: :till do
    get "/", to: "registers#show"
    post "settings", to: "registers#update"
    get "day", to: "registers#day"
    post "clock", to: "people#clock"
    post "person", to: "people#create"
    delete "person", to: "people#destroy"
    get "closings/now", to: "closings#now"
    resources :closings, only: %i[index show create]
    resources :items, only: %i[create]
    post "items/:id", to: "items#update", as: nil
    post "items/:id/archive", to: "items#archive", as: nil
    post "items/:id/stock", to: "stock#update", as: nil
    resources :photos, only: %i[create]
    get "passes", to: "passes#index"
    post "passes/:id/undo", to: "passes#undo", as: :undo_pass
    resources :sales, only: %i[index show create] do
      post :cancel, on: :member
      resources :refunds, only: %i[create]
    end
    resources :orders, only: %i[index] do
      get :closed, on: :collection
      post :stage, on: :member
      post :cancel, on: :member
    end
    get "store", to: "stores#show"
    post "store", to: "stores#update", as: nil
    post "store/pause", to: "stores#pause", as: :store_pause
    post "store/prep", to: "stores#prep", as: :store_prep
  end

  # Team accounts, for the dashboard: sign-in, organisations, members and the
  # keys they manage (App::BaseController). Session tokens only.
  scope "/invoicing", module: :invoicing, as: :invoicing do
    get "summary", to: "overviews#summary"
    get "settings", to: "overviews#settings"
    post "settings", to: "overviews#update"
  end

  scope "/app", module: :app, as: :app do
    post "sign_in", to: "sign_ins#create"
    post "sign_in/verify", to: "sign_ins#verify"
    resource :session, only: %i[destroy]
    resources :sessions, only: %i[index destroy]
    get "payouts/options", to: "payouts#options"
    post "payouts/schedule", to: "payouts#schedule"
    post "payouts", to: "payouts#create"
    resource :profile, only: %i[show update], controller: :profile
    # Notifications on this device. The browser's address for them is sent in the body, never in a URL.
    resource :push, only: %i[create update destroy] do
      post :status
    end
    post "invites/preview", to: "invites#preview"
    post "invites/:id/accept", to: "invites#accept"
    resources :organisations, only: %i[create update] do
      resource :team, only: %i[show], controller: :team
      resources :members, only: %i[update destroy]
      resources :invites, only: %i[create destroy]
      resources :audit_events, only: %i[index]
      resource :billing, only: %i[show], controller: :billing do
        get :invoices
        post :plan
        post :portal
        post :sync
      end
      resources :deals, only: %i[index create] do
        post :stop, on: :member
      end
      resource :gift_cards, only: %i[show update]
      resource :features, only: %i[show]
      resources :discounts, only: %i[index create] do
        post :stop, on: :member
      end
      resource :rewards, only: %i[show update destroy]
      resource :subscriptions, only: %i[show]
      resource :staff_settings, only: %i[show update], controller: :staff_settings
      get "staff_report", to: "staff_settings#report"
      resources :shifts, only: %i[index create update destroy]
      resources :locations, :tills, :staff, only: %i[index create update destroy]
      put "customers/lapsed_days", to: "customers#lapsed_days"
      resources :customers, only: %i[index show] do
        resources :notes, only: %i[create destroy], controller: :customer_notes
      end
      put "customer_messages/automatic/:moment", to: "customer_messages#automatic"
      delete "customer_messages/automatic/:moment", to: "customer_messages#stop_automatic"
      resources :customer_messages, only: %i[index create]
      get "reports/sales", to: "reports#sales"
      get "reports/statement", to: "reports#statement"
      get "reports/journal", to: "reports#journal"
      get "reports/books", to: "reports#books"
      put "reports/books", to: "reports#save_books"
      get "reports/emails", to: "reports#emails"
      put "reports/emails", to: "reports#save_emails"
      get "reports/calendar", to: "reports#calendar"
      get "reports/entries", to: "reports#entries"
      put "reports/time_zone", to: "reports#time_zone"
      resource :protection, only: %i[show update], controller: :protection
      resource :tax, only: %i[show update], controller: :tax do
        post :rates, action: :save_rate
        post "rates/:id", action: :save_rate, as: :rate
        delete "rates/:id", action: :archive_rate, as: nil
      end
      resources :api_keys, only: %i[index create destroy] do
        post :roll, on: :member
      end
    end
  end

  # Pictures of products, for anyone.
  get "photos/:id", to: "photos#show"

  # What the public status page shows. Nothing in it is private.
  get "/status", to: "status#show"

  # The sealed record of every payment. Nothing in it is private either.
  get "/books", to: "books#show"
  get "/books/proof", to: "books#proof"

  # Buyer checkout GraphQL (the checkout thread's GraphqlController).
  post "/graphql", to: "graphql#execute"

  # Ops console, for the web server only. The GraphQL API is read-only
  # (ruby/gems/jwallet-ops): it needs the web server's token (OPS_API_TOKEN) and an operator's session.
  # Its SELECT-only database role (OPS_DATABASE_URL) connects on first use.
  post "/ops/session", to: "operator_sessions#create"
  delete "/ops/session", to: "operator_sessions#destroy"
  # Finding a customer, and stopping or allowing one of their products. Names
  # are encrypted and rules live in core, so these go there.
  post "/ops/customers/search", to: "ops_customers#search"
  get "/ops/customers/:kind/:id", to: "ops_customers#show"
  post "/ops/customers/:kind/:id/stops", to: "ops_customers#stop"
  post "/ops/customers/:kind/:id/stops/:stop_id/undo", to: "ops_customers#allow"
  # Questions from the help centre: the form, the mailed link, and support's inbox.
  post "/help/requests", to: "help#create"
  post "/help/link", to: "help#open"
  post "/help/link/replies", to: "help#reply"
  get "/ops/help", to: "ops_help#index"
  get "/ops/help/:id", to: "ops_help#show"
  post "/ops/help/:id/answers", to: "ops_help#answer"
  post "/ops/help/:id/close", to: "ops_help#close"
  get "/ops/personal-data", to: "ops_personal_data#show"
  post "/ops/personal-data/lookups", to: "ops_personal_data#look_up"
  # Writing on the public status page. Core checks the operator's role.
  post "/ops/incidents", to: "ops_incidents#create"
  post "/ops/incidents/:id/updates", to: "ops_incidents#update"
  # Turning features on and off, for one shop or for all.
  get "/ops/features", to: "ops_features#index"
  get "/ops/features/:key", to: "ops_features#show"
  post "/ops/features/:key/changes", to: "ops_features#change"
  scope "/ops/risk", controller: :ops_risk do
    post "reviews/:id/decision", action: :decide
    post "entries", action: :add_entry
    delete "entries/:id", action: :remove_entry
    post "rules/try", action: :try_rule
    post "rules", action: :add_rule
    delete "rules/:id", action: :remove_rule
  end
  mount Jwallet::Ops::GraphqlApp.new(authenticate: OperatorSessions.method(:authenticate)) => "/ops/graphql"
end
