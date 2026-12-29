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

  def accounts_stub = @accounts_stub ||= instance_double(PB::AccountsService::Stub)

  def merchant_id = "11111111-1111-4111-8111-111111111111"
  def secret = "sk_test_spec"

  def auth_headers(extra = {}) = { "Authorization" => "Bearer #{secret}" }.merge(extra)

  # A team member signed in to the dashboard, looking at merchant_id.
  def session_token = "ses_spec"

  def session_headers(extra = {})
    { "Authorization" => "Bearer #{session_token}", "JWallet-Merchant" => merchant_id }.merge(extra)
  end

  def sign_in_as(role, user_id: "44444444-4444-4444-8444-444444444444", locations: nil)
    staff = %w[business.view till.sell payments.manage]
    permissions = { owner: staff + %w[developers.manage account.manage team.manage billing.manage payouts.manage],
                    developer: staff + %w[developers.manage], support: staff, viewer: %w[business.view],
                    manager: %w[till.sell location.run], cashier: %w[till.sell] }.fetch(role)
    allow(accounts_stub).to receive(:record_audit_event).and_return(PB::AccountsEmpty.new)
    allow(accounts_stub).to receive(:authenticate_session) do |request, **|
      raise grpc_error(GRPC::Unauthenticated, "sign in again", "session_invalid") unless request.token == session_token

      known = ["", merchant_id].include?(request.merchant_id)
      raise grpc_error(GRPC::NotFound, "merchant not found", "resource_missing") unless known

      access = PB::MerchantAccess.new(organisation_id:, merchant_id:, mode: "TEST", role: role.to_s.upcase, permissions:,
                                      within: locations && PB::LocationLimit.new(location_ids: locations))
      PB::AuthenticateSessionResponse.new(session_id: "session-1", user: PB::TeamUser.new(id: user_id, email: "ana@example.com"),
                                          access: request.merchant_id.empty? ? nil : access)
    end
  end

  # What the member's profile says, for endpoints that check it.
  def member_of_organisation(role, permissions: %w[business.view], locations: nil)
    organisation = PB::Organisation.new(id: organisation_id, name: "Kinfolk", role: role.to_s.upcase, permissions:,
                                        test_merchant_id: merchant_id, live_merchant_id:,
                                        within: locations && PB::LocationLimit.new(location_ids: locations))
    allow(accounts_stub).to receive(:get_profile).and_return(PB::Profile.new(organisations: [organisation]))
  end

  def organisation_id = "55555555-5555-4555-8555-555555555555"
  def live_merchant_id = "66666666-6666-4666-8666-666666666666"
  def grpc_error(type, message, code) = type.new(message, { "error-code" => code })

  def grpc_order(id: "22222222-2222-4222-8222-222222222222", merchant: merchant_id, status: :ORDER_STATUS_CREATED, amount: 2_000)
    PB::Order.new(id:, merchant_id: merchant, intent: :ORDER_INTENT_CAPTURE, status:, merchant_reference: "inv-7",
                  amount: PB::Money.new(amount_minor: amount, currency: "USD"),
                  created_at: Google::Protobuf::Timestamp.new(seconds: 1_796_000_000))
  end

  def json = JSON.parse(response.body)
end

RSpec.configure do |config|
  config.include CoreDoubles
  config.include ActiveSupport::Testing::TimeHelpers
  config.before do
    Rails.cache.clear
    CoreClient.stub!(orders: orders_stub, merchants: merchants_stub, webhooks: webhooks_stub, accounts: accounts_stub)
    allow(merchants_stub).to receive(:authenticate_api_key) do |request, **|
      raise GRPC::Unauthenticated.new("invalid API key", { "error-code" => "api_key_invalid" }) unless request.secret == secret

      PB::AuthenticateApiKeyResponse.new(merchant_id:, api_key_id: "33333333-3333-4333-8333-333333333333")
    end
  end
  config.after { CoreClient.reset! }
  config.disable_monkey_patching!
  config.order = :random
end
