# frozen_string_literal: true

# Buyer wallet reads and moves, as calls to core's WalletService.
module Wallets
  V1 = Jwallet::Core::V1
  CURRENCY = /\A[A-Z]{3}\z/
  UUID = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/i
  # A sandbox cap so a typo cannot mint absurd test money (10,000.00 USD).
  TEST_FUNDS_LIMIT = 1_000_000

  class Invalid < StandardError; end

  module_function

  def find(core, buyer_id:, currency:, deadline:)
    raise GraphQL::ExecutionError, "currency must be an ISO 4217 code such as USD" unless CURRENCY.match?(currency)

    wallet_id = Checkout.wallet_id(core, buyer_id:, currency:, deadline:)
    available = core.wallet.get_balance(V1::GetBalanceRequest.new(wallet_id:), deadline:).available
    { id: wallet_id, currency:, available: }
  end

  # A page of the wallet's statement: { entries:, next_cursor: }.
  def activity(core, wallet_id:, first:, after:, deadline:)
    raise GraphQL::ExecutionError, "first must be between 1 and 100" unless first.between?(1, 100)

    response = core.wallet.list_activity(V1::ListActivityRequest.new(wallet_id:, limit: first, cursor: after.to_s), deadline:)
    { entries: response.entries.to_a, next_cursor: response.next_cursor.presence }
  rescue GRPC::InvalidArgument
    raise GraphQL::ExecutionError, "after is not a cursor from this list"
  end

  # Validates an amount from a mutation and returns it as core Money.
  def money!(amount_minor, currency, limit: nil)
    raise Invalid, "currency must be an ISO 4217 code such as USD" unless CURRENCY.match?(currency.to_s)
    raise Invalid, "amount must be more than zero" unless amount_minor.to_i.positive?
    raise Invalid, "amount is above the sandbox limit" if limit && amount_minor.to_i > limit

    V1::Money.new(amount_minor: amount_minor.to_i, currency:)
  end
end
