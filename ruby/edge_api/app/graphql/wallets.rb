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

    { currency:, **Checkout.wallet(core, buyer_id:, currency:, deadline:) }
  end

  # A page of what moved: { entries:, next_cursor: }. filter: search, kinds, from and before, each optional.
  def activity(core, wallet_id:, first:, after:, deadline:, **filter)
    raise GraphQL::ExecutionError, "first must be between 1 and 100" unless first.between?(1, 100)

    request = V1::ListActivityRequest.new(wallet_id:, limit: first, cursor: after.to_s, **wanted(**filter))
    response = core.wallet.list_activity(request, deadline:)
    { entries: response.entries.to_a, next_cursor: response.next_cursor.presence }
  rescue GRPC::InvalidArgument => e
    raise GraphQL::ExecutionError, e.details.include?("cursor") ? "after is not a cursor from this list" : e.details
  end

  def wanted(search: nil, kinds: nil, from: nil, before: nil)
    { search: search.to_s, kinds: kinds.to_a.map { :"ACTIVITY_KIND_#{it}" }, from: stamp(from), before: stamp(before) }.compact
  end

  def stamp(time) = time && Google::Protobuf::Timestamp.new(seconds: time.to_i, nanos: time.nsec)

  # The wallet's months, newest first.
  def statements(core, wallet_id:, time_zone:, months:, deadline:)
    core.wallet.list_statements(V1::ListStatementsRequest.new(wallet_id:, time_zone:, months:), deadline:).months.to_a
  rescue GRPC::InvalidArgument => e
    raise GraphQL::ExecutionError.new(e.details, extensions: { code: "INVALID" })
  end

  # Validates an amount from a mutation and returns it as core Money.
  def money!(amount_minor, currency, limit: nil)
    raise Invalid, "currency must be an ISO 4217 code such as USD" unless CURRENCY.match?(currency.to_s)
    raise Invalid, "amount must be more than zero" unless amount_minor.to_i.positive?
    raise Invalid, "amount is above the sandbox limit" if limit && amount_minor.to_i > limit

    V1::Money.new(amount_minor: amount_minor.to_i, currency:)
  end
end
