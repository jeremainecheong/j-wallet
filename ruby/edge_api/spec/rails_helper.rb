# frozen_string_literal: true

ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rspec/rails"
require_relative "support/openapi_contract"

# Core's protobuf messages. (V1 alone is the controllers' namespace.)
PB = Jwallet::Core::V1

# Request specs replace core with doubles; no live core or database needed.
module CoreDoubles
  def orders_stub = @orders_stub ||= instance_double(PB::OrdersService::Stub)
  def merchants_stub = @merchants_stub ||= instance_double(PB::MerchantsService::Stub)
  def webhooks_stub = @webhooks_stub ||= instance_double(PB::WebhookEndpointsService::Stub)

  def merchant_id = "11111111-1111-4111-8111-111111111111"
  def secret = "sk_test_spec"

  def auth_headers(extra = {}) = { "Authorization" => "Bearer #{secret}" }.merge(extra)

  def grpc_order(id: "22222222-2222-4222-8222-222222222222", merchant: merchant_id, status: :ORDER_STATUS_CREATED, amount: 2_000)
    PB::Order.new(id:, merchant_id: merchant, intent: :ORDER_INTENT_CAPTURE, status:, merchant_reference: "inv-7",
                  amount: PB::Money.new(amount_minor: amount, currency: "USD"),
                  created_at: Google::Protobuf::Timestamp.new(seconds: 1_796_000_000))
  end

  def json = JSON.parse(response.body)
end

RSpec.configure do |config|
  config.include CoreDoubles
  config.before do
    Rails.cache.clear
    CoreClient.stub!(orders: orders_stub, merchants: merchants_stub, webhooks: webhooks_stub)
    allow(merchants_stub).to receive(:authenticate_api_key) do |request, **|
      raise GRPC::Unauthenticated.new("invalid API key", { "error-code" => "api_key_invalid" }) unless request.secret == secret

      PB::AuthenticateApiKeyResponse.new(merchant_id:, api_key_id: "33333333-3333-4333-8333-333333333333")
    end
  end
  config.after { CoreClient.reset! }
  config.disable_monkey_patching!
  config.order = :random
end
