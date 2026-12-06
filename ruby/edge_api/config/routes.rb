# frozen_string_literal: true

Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check

  # Merchant REST API, authenticated with secret API keys (V1::BaseController).
  namespace :v1 do
    resources :orders, only: %i[index show create] do
      post :capture, on: :member
    end
    resources :webhook_endpoints, only: %i[index create] do
      member do
        post :disable
        post :resend
        get :deliveries
      end
    end
  end

  # Buyer checkout GraphQL (the checkout thread's GraphqlController).
  post "/graphql", to: "graphql#execute"
end
