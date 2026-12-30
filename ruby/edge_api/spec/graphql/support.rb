# frozen_string_literal: true

# Runs buyer GraphQL operations against JwalletSchema with core's gRPC stubs
# replaced by doubles, so no core or database is needed.
module BuyerGraphqlHelpers
  V1 = Jwallet::Core::V1
  BUYER_ID = "7d5c1a2e-3f4b-4c5d-8e9f-0a1b2c3d4e5f"
  ORDER_ID = "0b6f3a8c-1d2e-4f50-9a1b-2c3d4e5f6a7b"
  WALLET_ID = "5e4d3c2b-1a09-4f8e-9d7c-6b5a4f3e2d1c"
  ATTEMPT_ID = "9a8b7c6d-5e4f-4a3b-8c2d-1e0f9a8b7c6d"

  # The core services a query may call, each with its stub below.
  CORE = %i[
    orders wallet card_payments funding buyers identity emails payment_links money_requests bank_topups till push passkeys
    rewards customers savings schedules spending discounts prepaid deals gift_cards subscriptions store invoices personal_data
    ledger_log
  ].freeze

  def orders_stub = @orders_stub ||= instance_double(V1::OrdersService::Stub)
  def wallet_stub = @wallet_stub ||= instance_double(V1::WalletService::Stub)
  def card_payments_stub = @card_payments_stub ||= instance_double(V1::CardPaymentsService::Stub)
  def funding_stub = @funding_stub ||= instance_double(V1::FundingService::Stub)
  def identity_stub = @identity_stub ||= instance_double(V1::IdentityService::Stub)
  def buyers_stub = @buyers_stub ||= instance_double(V1::BuyersService::Stub)
  def emails_stub = @emails_stub ||= instance_double(V1::EmailsService::Stub)
  def rewards_stub = @rewards_stub ||= instance_double(V1::RewardsService::Stub, get_order_reward: V1::GetOrderRewardResponse.new)
  def customers_stub = @customers_stub ||= instance_double(V1::CustomersService::Stub)
  def bank_topups_stub = @bank_topups_stub ||= instance_double(V1::BankTopupsService::Stub)
  def money_requests_stub = @money_requests_stub ||= instance_double(V1::MoneyRequestsService::Stub)
  def schedules_stub = @schedules_stub ||= instance_double(V1::SchedulesService::Stub)
  def spending_stub = @spending_stub ||= instance_double(V1::SpendingService::Stub)
  def savings_stub = @savings_stub ||= instance_double(V1::SavingsService::Stub)
  def push_stub = @push_stub ||= instance_double(V1::PushService::Stub)
  def passkeys_stub = @passkeys_stub ||= instance_double(V1::PasskeysService::Stub)
  def payment_links_stub = @payment_links_stub ||= instance_double(V1::PaymentLinksService::Stub)
  def subscriptions_stub = @subscriptions_stub ||= instance_double(V1::SubscriptionsService::Stub)
  def store_stub = @store_stub ||= instance_double(V1::StoreService::Stub)
  def invoices_stub = @invoices_stub ||= instance_double(V1::InvoicesService::Stub)
  def personal_data_stub = @personal_data_stub ||= instance_double(V1::PersonalDataService::Stub)
  def ledger_log_stub = @ledger_log_stub ||= instance_double(V1::LedgerLogService::Stub)
  def till_stub = @till_stub ||= instance_double(V1::TillService::Stub)
  def deals_stub = @deals_stub ||= instance_double(V1::DealsService::Stub)
  def gift_cards_stub = @gift_cards_stub ||= instance_double(V1::GiftCardsService::Stub)
  def discounts_stub = @discounts_stub ||= instance_double(V1::DiscountsService::Stub)
  def prepaid_stub = @prepaid_stub ||= instance_double(V1::PrepaidService::Stub)
  def workflows = @workflows ||= class_double(PaymentWorkflows, start: true, signal: true)
  def identity_checks = @identity_checks ||= class_double(IdentityVerifications)
  def saved_cards = @saved_cards ||= class_double(SavedCardWorkflows)

  def tokens = @tokens ||= BuyerToken.new("x" * 32)
  def gift_tokens = @gift_tokens ||= GiftToken.new("y" * 32)
  def guest_tokens = @guest_tokens ||= GuestPaymentToken.new("y" * 32)

  def run_graphql(query, variables: {}, buyer_id: BUYER_ID, demo_sign_in: false, show_sign_in_codes: false,
                  demo_inbox: false, cookie_session: false)
    core = Struct.new(*CORE).new(*CORE.map { public_send(:"#{it}_stub") })
    context = { core:, workflows:, identity_checks:, saved_cards:, buyer_id:, buyer_tokens: tokens, guest_tokens:, gift_tokens:,
                cookie_session:, address: "203.0.113.1", user_agent: "Safari",
                demo_sign_in:, show_sign_in_codes:, demo_inbox: }
    JwalletSchema.execute(query, variables:, context:).to_h
  end

  # A core refusal with its machine-readable error-code trailer.
  def refused(code, message) = GRPC::FailedPrecondition.new(message, { "error-code" => code })

  def usd(minor) = V1::Money.new(amount_minor: minor, currency: "USD")

  def order_proto(status: :ORDER_STATUS_CREATED, intent: :ORDER_INTENT_CAPTURE, amount: 2_500, **)
    V1::Order.new(id: ORDER_ID, merchant_id: "m-1", intent:, amount: usd(amount), status:, merchant_reference: "INV-7", **)
  end

  def shop_reward(usable: 0, credit: usable, stamps: 0, program: stamp_card)
    V1::GetOrderRewardResponse.new(
      usable_minor: usable,
      reward: V1::BuyerReward.new(merchant_id: "m-1", merchant_name: "Corner Shop", program:, stamps:, credit: usd(credit),
                                  visits: 3)
    )
  end

  def stamp_card
    V1::RewardProgram.new(kind: "STAMPS", currency: "USD", every: 10, reward_amount_minor: 450, min_purchase_minor: 300,
                          expiry_months: 12)
  end

  def attempt_proto(status: :CARD_PAYMENT_STATUS_PENDING, client_secret: "", buyer_id: BUYER_ID, **)
    V1::CardPaymentAttempt.new(attempt_id: ATTEMPT_ID, kind: "ORDER", order_id: ORDER_ID, status:, client_secret:,
                               amount: usd(2_500), capture_method: "automatic", stripe_payment_method_id: "pm_card_visa",
                               buyer_id:, **)
  end

  def stub_order(order = order_proto)
    allow(orders_stub).to receive(:get_order).with(having_attributes(id: order.id), anything)
                                             .and_return(V1::GetOrderResponse.new(order:))
  end

  def stub_wallet(balance:)
    opened = V1::OpenWalletResponse.new(wallet_id: WALLET_ID)
    opening = having_attributes(owner_id: BUYER_ID, currency: "USD")
    allow(wallet_stub).to receive(:open_wallet).with(opening, anything).and_return(opened)
    balance = V1::GetBalanceResponse.new(available: usd(balance), reserved: usd(0))
    allow(wallet_stub).to receive(:get_balance).with(having_attributes(wallet_id: WALLET_ID), anything).and_return(balance)
  end
end
