# frozen_string_literal: true

# Card top-ups: a buyer adds money to their wallet by card through Stripe.
#
# start creates the top-up and its card payment attempt in one transaction;
# the caller then runs PaymentWorkflow for the attempt, as for any card
# payment. The wallet is credited only when card payments reports the
# attempt CAPTURED, from the platform's Stripe balance (stripe_pending), so
# stored value is always backed by money Stripe says it holds.
module Topups
  TABLE = Sequel[:wallet][:topups]
  EVENTS_TOPIC = "jwallet.ledger.v1"
  # Sandbox guard rail: the most one top-up may add, in minor units.
  MAX_AMOUNT_MINOR = 1_000_000

  class NotFound < StandardError; end
  class InvalidRequest < StandardError; end

  module_function

  # Starts a top-up once per idempotency key. Returns {"topup" => topup Hash,
  # "payment_attempt" => the card attempt for PaymentWorkflow}.
  def start(db, actor:, key:, wallet_id:, amount:, stripe_payment_method_id:)
    Start.new(db).call(actor:, key:, wallet_id:, amount:, stripe_payment_method_id:)
  end

  def find!(db, topup_id)
    raise NotFound, "top-up #{topup_id} not found" unless Jwallet::Shared::Ids.uuid?(topup_id)

    db[TABLE].where(id: topup_id).first or raise NotFound, "top-up #{topup_id} not found"
  end

  # The card payments settlement handler for TOPUP attempts.
  def settlement = Settlement

  def to_h(row)
    {
      "id" => row[:id], "wallet_id" => row[:wallet_id], "payment_attempt_id" => row[:payment_attempt_id],
      "amount_minor" => row[:amount], "currency" => row[:currency], "status" => row[:status], "journal_id" => row[:journal_id]
    }
  end
end
