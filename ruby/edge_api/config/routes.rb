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
      end
      resources :refunds, only: %i[index create]
    end
    resource :account, only: %i[show] do
      post :onboarding_link
    end
    resource :balance, only: %i[show], controller: :balance
    resources :holds, only: %i[index]
    resources :payouts, only: %i[index show]
    resources :disputes, only: %i[index show]
    post "disputes/:id", to: "disputes#update", as: nil
    post "disputes/:id/close", to: "disputes#close", as: :close_dispute
    resources :webhook_endpoints, only: %i[index show create] do
      member do
        post :disable
        post :resend
        get :deliveries
      end
    end
    match "*path", to: "unknown_routes#show", via: :all, as: nil
  end

  # Buyer checkout GraphQL (the checkout thread's GraphqlController).
  post "/graphql", to: "graphql#execute"

  # Ops console, read-only (ruby/gems/jwallet-ops), for the web server only:
  # it needs the web server's token (OPS_API_TOKEN) and an operator's session.
  # Its SELECT-only database role (OPS_DATABASE_URL) connects on first use.
  post "/ops/session", to: "operator_sessions#create"
  delete "/ops/session", to: "operator_sessions#destroy"
  mount Jwallet::Ops::GraphqlApp.new(authenticate: OperatorSessions.method(:authenticate)) => "/ops/graphql"
end
