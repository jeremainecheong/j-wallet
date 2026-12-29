# frozen_string_literal: true

require "grpc"
require "jwallet_proto"

# gRPC stubs for core, the single writer of money. edge_api reads and changes
# data only through these. Stubs are thread-safe and shared by all requests.
#
#   CoreClient.orders.get_order(Jwallet::Core::V1::GetOrderRequest.new(id:), deadline: CoreClient.deadline)
module CoreClient
  V1 = Jwallet::Core::V1

  module_function

  def address = ENV.fetch("CORE_GRPC_ADDR", "localhost:50051")

  # Per-call deadline. A call that times out may still commit in core, so
  # every mutating call carries an idempotency key the client can retry with.
  def deadline = Time.now + Float(ENV.fetch("CORE_GRPC_TIMEOUT", "5"))

  def orders = @orders ||= V1::OrdersService::Stub.new(address, :this_channel_is_insecure)
  def wallet = @wallet ||= V1::WalletService::Stub.new(address, :this_channel_is_insecure)
  def merchants = @merchants ||= V1::MerchantsService::Stub.new(address, :this_channel_is_insecure)
  def card_payments = @card_payments ||= V1::CardPaymentsService::Stub.new(address, :this_channel_is_insecure)
  def webhooks = @webhooks ||= V1::WebhookEndpointsService::Stub.new(address, :this_channel_is_insecure)
  def refunds = @refunds ||= V1::RefundsService::Stub.new(address, :this_channel_is_insecure)
  def funds = @funds ||= V1::FundsService::Stub.new(address, :this_channel_is_insecure)
  def payouts = @payouts ||= V1::PayoutsService::Stub.new(address, :this_channel_is_insecure)
  def funding = @funding ||= V1::FundingService::Stub.new(address, :this_channel_is_insecure)
  def disputes = @disputes ||= V1::DisputesService::Stub.new(address, :this_channel_is_insecure)
  def buyers = @buyers ||= V1::BuyersService::Stub.new(address, :this_channel_is_insecure)
  def onboarding = @onboarding ||= V1::OnboardingService::Stub.new(address, :this_channel_is_insecure)
  def identity = @identity ||= V1::IdentityService::Stub.new(address, :this_channel_is_insecure)
  def emails = @emails ||= V1::EmailsService::Stub.new(address, :this_channel_is_insecure)
  def accounts = @accounts ||= V1::AccountsService::Stub.new(address, :this_channel_is_insecure)
  def billing = @billing ||= V1::BillingService::Stub.new(address, :this_channel_is_insecure)
  def operators = @operators ||= V1::OperatorsService::Stub.new(address, :this_channel_is_insecure)

  # Specs swap in doubles, by stub name: CoreClient.stub!(orders: double).
  def stub!(**stubs)
    stubs.each { |name, stub| instance_variable_set(:"@#{name}", stub) if stub }
  end

  def reset! = instance_variables.each { |name| remove_instance_variable(name) }
end
