# frozen_string_literal: true

# Asking for money and answering, as calls to core's MoneyRequestsService.
module MoneyRequests
  V1 = Jwallet::Core::V1

  # Core's error-code trailer => user error code. Core's message is written
  # for the person who will read it.
  REFUSALS = {
    "request_closed" => :NOT_PAYABLE,
    "resource_missing" => :NOT_FOUND,
    "account_required" => :NOT_ALLOWED,
    "reminder_too_soon" => :RATE_LIMITED,
    "too_many_requests" => :RATE_LIMITED,
    "parameter_invalid" => :INVALID,
    "idempotency_key_reused" => :INVALID
  }.freeze
  UNKNOWN = [GRPC::Aborted, GRPC::Unavailable, GRPC::DeadlineExceeded].freeze

  module_function

  # A request by id; nil when there is none.
  def find(core, id, viewer_id:, deadline:)
    core.money_requests.get_money_request(V1::GetMoneyRequestRequest.new(id:, viewer_id: viewer_id.to_s), deadline:).request
  rescue GRPC::NotFound
    nil
  end

  def incoming(core, buyer_id:, deadline:)
    core.money_requests.list_incoming(V1::ListIncomingRequest.new(buyer_id:), deadline:).requests
  end

  def asks(core, buyer_id:, first:, after:, deadline:)
    raise GraphQL::ExecutionError, "first must be between 1 and 50" unless first.between?(1, 50)

    page = core.money_requests.list_asks(V1::ListAsksRequest.new(requester_id: buyer_id, limit: first, cursor: after.to_s),
                                         deadline:)
    { entries: page.asks, next_cursor: page.next_cursor.presence }
  rescue GRPC::InvalidArgument
    raise GraphQL::ExecutionError, "after is not a cursor from this list"
  end

  def blocked(core, buyer_id:, deadline:)
    core.money_requests.list_blocked_requesters(V1::ListBlockedRequestersRequest.new(buyer_id:), deadline:).blocked
  end

  # [user error code, message] for a refusal; raises what is not one.
  def refusal(error)
    kyc = Kyc.refusal(error)
    return kyc if kyc

    reason = error.metadata.to_h["error-code"]
    return [:INSUFFICIENT_FUNDS, "Your balance does not cover this yet"] if reason == "insufficient_funds"
    return [REFUSALS.fetch(reason), error.details] if REFUSALS.key?(reason)
    return [:RETRY, "We could not confirm this. Try again; it will not happen twice."] if UNKNOWN.any? do |type|
      error.is_a?(type)
    end

    raise error
  end
end
