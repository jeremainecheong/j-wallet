# frozen_string_literal: true

# Fraud checks: a score for every payment, top-up, transfer and payout, taken
# before money moves (docs/architecture/0016-fraud-checks.md).
#
# A use case asks once, before its transaction, and obeys inside it:
#
#   risk = Risk.check(operation: "transfer", actor:, key:, amount:, from_wallet_id:, to_wallet_id:)
#   result = Idempotency.settle(..., refusals: { **REFUSALS, **Risk::REFUSALS }) do
#     risk.enforce!(db)
#     move_the_money
#   end
#   risk.record(result["transfer_id"])
#
# What an answer means:
#   ALLOW  it goes ahead.
#   HOLD   somebody looks first. A payment is taken and the shop's money kept
#          back; a transfer, top-up or payout does not happen, and once staff
#          approve it, asking again lets it through.
#   BLOCK  it is refused. A score alone only ever blocks payments, where there
#          is another way to pay; everything else waits for a person.
#
# Checking never raises and never takes longer than the time limits in
# Risk::Db. When it cannot answer, Fallback decides by amount alone.
module Risk
  OPERATIONS = %w[card_payment wallet_payment top_up transfer payout].freeze
  PAYMENTS = %w[card_payment wallet_payment].freeze
  # enforce: act on the answer. observe: record what it would have done and
  # let everything through. off: do nothing at all.
  MODES = %w[enforce observe off].freeze

  # Not now, or not like this. code says what the person can do about it; the
  # message is for them, so it never says what gave them away.
  class Refused < StandardError
    MESSAGES = {
      "payment_blocked" => "We could not take this payment. Try another way to pay.",
      "sign_in_to_pay" => "Sign in to pay by card here. It takes one emailed code.",
      "under_review" => "We are checking this to keep your money safe. We will email you when you can try again.",
      "stopped_for_safety" => "We cannot do this for you. Contact support if you think that is wrong.",
      "check_unavailable" => "We could not check this just now. Nothing has moved. Try again in a few minutes."
    }.freeze

    attr_reader :code

    def initialize(code, message = MESSAGES.fetch(code))
      @code = code
      super(message)
    end
  end

  # For Idempotency.settle: once refused, that key stays refused.
  REFUSALS = { Refused => %i[code message] }.freeze

  # Where a request came from: keyed hashes edge_api makes of the address and
  # of the browser's own id. nil when unknown.
  Origin = Data.define(:address, :device)
  NOWHERE = Origin.new(address: nil, device: nil)

  @mode = nil
  @observer = nil

  class << self
    attr_writer :mode, :observer

    def mode = Fiber[:jwallet_risk_mode] || (@mode ||= configured)

    # Told about each check (operation:, action:, degraded:, seconds:), each
    # error that made one fall back, and how many could not be saved. The
    # server counts them.
    def observer = @observer || Silent

    # Runs the block with another mode. For history that is written in bulk
    # (the demo) and for specs. Not per thread.
    def with_mode(mode)
      before = @mode
      @mode = mode
      yield
    ensure
      @mode = before
    end

    # Acts on the answers in this block only, whatever everybody else does.
    def enforcing
      before = Fiber[:jwallet_risk_mode]
      Fiber[:jwallet_risk_mode] = "enforce"
      yield
    ensure
      Fiber[:jwallet_risk_mode] = before
    end

    def origin = Fiber[:jwallet_risk_origin] || NOWHERE

    def with_origin(origin)
      before = Fiber[:jwallet_risk_origin]
      Fiber[:jwallet_risk_origin] = origin
      yield
    ensure
      Fiber[:jwallet_risk_origin] = before
    end

    private

    def configured
      ENV.fetch("RISK_MODE", "").then { it.empty? ? "enforce" : it }.tap do |mode|
        raise ArgumentError, "RISK_MODE must be one of #{MODES.join(', ')}" unless MODES.include?(mode)
      end
    end
  end

  # Extended by observers that care about one of these only.
  module Listening
    def checked(**) = nil
    def failed(_error) = nil
    def unsaved(_count) = nil
  end

  module Silent
    extend Listening
  end

  module_function

  # Scores one request. amount is a Money, or nil with an order_id. The rest is
  # what the caller knows: buyer_id, merchant_id, order_id, from_wallet_id,
  # to_wallet_id, card (Stripe's payment method id).
  def check(operation:, actor:, key:, **facts)
    raise ArgumentError, "unknown operation #{operation}" unless OPERATIONS.include?(operation)
    return Unchecked if mode == "off"

    Assess.new(operation:, actor:, key:, **facts).call
  end

  # The same for many wallet payments at once: requests are {actor:, key:,
  # origin:, order_id:, from_wallet_id:}. Returns their checks in order.
  def check_wallet_payments(requests)
    return requests.map { Unchecked } if mode == "off"

    AssessMany.new(requests).call
  end

  # A card was declined. Counts towards the next attempt from the same place.
  def declined(reference_id) = Writer.outcome(reference_id, "DECLINED")

  # The card's owner says they never made this payment.
  def disputed(order_id) = Writer.order_outcome(order_id, "DISPUTED")

  # Notes the browser a buyer signed in from. True when it is one they have
  # not used before, although they have used others: worth an email. Runs in
  # the caller's transaction.
  def signed_in(db, buyer_id:, device: origin.device)
    device ? Devices.seen(db, buyer_id, device) : false
  end

  # Stops waiting for the background writer (specs, and on shutdown).
  def flush = Writer.flush
end
