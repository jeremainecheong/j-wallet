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
  # Long enough to sit out a database server handing over to another (up to 5
  # seconds) and one repeat.
  def deadline = Time.now + Float(ENV.fetch("CORE_GRPC_TIMEOUT", "8"))

  def orders = @orders ||= build(V1::OrdersService)
  def payment_links = @payment_links ||= build(V1::PaymentLinksService)
  def tax = @tax ||= build(V1::TaxService)
  def invoices = @invoices ||= build(V1::InvoicesService)
  def reports = @reports ||= build(V1::ReportsService)
  def till = @till ||= build(V1::TillService)
  def staff = @staff ||= build(V1::StaffService)
  def store = @store ||= build(V1::StoreService)
  def locations = @locations ||= build(V1::LocationsService)
  def wallet = @wallet ||= build(V1::WalletService)
  def merchants = @merchants ||= build(V1::MerchantsService)
  def card_payments = @card_payments ||= build(V1::CardPaymentsService)
  def webhooks = @webhooks ||= build(V1::WebhookEndpointsService)
  def refunds = @refunds ||= build(V1::RefundsService)
  def funds = @funds ||= build(V1::FundsService)
  def payouts = @payouts ||= build(V1::PayoutsService)
  def funding = @funding ||= build(V1::FundingService)
  def prepaid = @prepaid ||= build(V1::PrepaidService)
  def deals = @deals ||= build(V1::DealsService)
  def gift_cards = @gift_cards ||= build(V1::GiftCardsService)
  def discounts = @discounts ||= build(V1::DiscountsService)
  def disputes = @disputes ||= build(V1::DisputesService)
  def bank_topups = @bank_topups ||= build(V1::BankTopupsService)
  def buyers = @buyers ||= build(V1::BuyersService)
  def onboarding = @onboarding ||= build(V1::OnboardingService)
  def identity = @identity ||= build(V1::IdentityService)
  def money_requests = @money_requests ||= build(V1::MoneyRequestsService)
  def savings = @savings ||= build(V1::SavingsService)
  def schedules = @schedules ||= build(V1::SchedulesService)
  def spending = @spending ||= build(V1::SpendingService)
  def passkeys = @passkeys ||= build(V1::PasskeysService)
  def emails = @emails ||= build(V1::EmailsService)
  def push = @push ||= build(V1::PushService)
  def accounts = @accounts ||= build(V1::AccountsService)
  def billing = @billing ||= build(V1::BillingService)
  def rewards = @rewards ||= build(V1::RewardsService)
  def customers = @customers ||= build(V1::CustomersService)
  def subscriptions = @subscriptions ||= build(V1::SubscriptionsService)
  def support = @support ||= build(V1::SupportService)
  def help_desk = @help_desk ||= build(V1::HelpDeskService)
  def personal_data = @personal_data ||= build(V1::PersonalDataService)
  def status = @status ||= build(V1::StatusService)
  def ledger_log = @ledger_log ||= build(V1::LedgerLogService)
  def risk = @risk ||= build(V1::RiskService)
  def features = @features ||= build(V1::FeaturesService)
  def operators = @operators ||= build(V1::OperatorsService)

  def build(service) = Jwallet::CoreStub.build(service, address, caller: "edge_api", interceptors: [RequestOrigin::Sender.new])

  # Specs swap in doubles, by stub name: CoreClient.stub!(orders: double).
  def stub!(**stubs)
    stubs.each { |name, stub| instance_variable_set(:"@#{name}", stub) if stub }
  end

  def reset! = instance_variables.each { |name| remove_instance_variable(name) }
end
