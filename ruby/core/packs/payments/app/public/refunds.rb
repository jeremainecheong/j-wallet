# frozen_string_literal: true

# Refunds: money returned against a captured payment. A refund is its own
# record and ledger journal, linked to the payment; a payment may be refunded
# in parts until nothing is left. An authorization that was never captured is
# voided, not refunded.
#
# Wallet payments are refunded to the buyer's wallet at once. Card payments
# are refunded through Stripe: the refund starts PENDING, a workflow asks
# Stripe, stores its re_ id with attach_stripe_refund, then reports the
# outcome with complete_card_refund or fail_card_refund.
#
# The platform keeps its fee: the merchant bears the whole refunded amount.
module Refunds
  TABLE = Sequel[:payments][:refunds]
  # Names the index: while there are few refunds, the database would rather read
  # the one on the status from end to end, and then refunds of different
  # payments at the same moment wait for each other until some are given up.
  BY_PAYMENT = Sequel.lit("payments.refunds@refunds_by_payment").freeze
  EVENTS_TOPIC = "jwallet.payments.v1"
  REASON_MAX = 500

  class NotFound < StandardError; end
  class InvalidRequest < StandardError; end
  # The payment cannot be refunded (not captured, or nothing left to refund).
  class NotRefundable < StandardError; end
  # A card refund's outcome contradicts the outcome already recorded.
  class Conflict < StandardError; end
  # The payment is under dispute, or was charged back: the card network, not
  # a refund, decides where that money goes.
  class Disputed < NotRefundable; end

  module_function

  # Refunds part or all of a payment, once per idempotency key. amount is a
  # Money; nil refunds whatever remains. Returns the refund as a Hash with
  # string keys.
  #
  # dispute_check, when given, is called with the locked payment ids inside
  # the transaction and returns a message when a dispute rules the refund
  # out (Disputes.refund_blocker; this pack cannot depend on cases).
  def create(db, actor:, key:, payment_id:, amount: nil, reason: "", dispute_check: nil)
    Create.new(db, dispute_check:).call(actor:, key:, payment_id:, amount:, reason:)
  end

  # Refunds part or all of an order, once per idempotency key, across its
  # captured payments: a split order's card leg first (back to the card the
  # buyer paid with), then its wallet leg. One refund per payment touched,
  # each with its own journal. amount nil refunds everything that remains.
  # Returns an Array of refund Hashes.
  def create_for_order(db, actor:, key:, order_id:, amount: nil, reason: "", dispute_check: nil)
    Create.new(db, dispute_check:).for_order(actor:, key:, order_id:, amount:, reason:)
  end

  # Refunds all that is left of an order, inside the caller's transaction. The
  # caller makes sure it happens once. Returns an Array of refund Hashes.
  def rest_of_order(db, order_id:, reason: "", dispute_check: nil)
    Create.new(db, dispute_check:).rest_of_order(order_id:, reason:)
  end

  # Every refund of an order, oldest first.
  def for_order(db, order_id)
    return [] unless Jwallet::Shared::Ids.uuid?(order_id)

    db[TABLE].where(order_id:).order(:created_at, :id).map { |row| to_h(row) }
  end

  # Order id => how much of it is refunded or on its way back. Read only.
  def totals_by_order(db, order_ids)
    return {} if order_ids.empty?

    db[TABLE].where(order_id: order_ids, status: %w[PENDING SUCCEEDED]).group(:order_id)
             .select_hash(:order_id, Sequel.function(:sum, :amount).as(:amount)).transform_values(&:to_i)
  end

  # Stores Stripe's re_ id on a PENDING card refund as soon as Stripe returns
  # it, before the outcome is known. Repeating it returns the refund unchanged.
  def attach_stripe_refund(db, refund_id:, stripe_refund_id:)
    Resolve.new(db).attach(refund_id:, stripe_refund_id:)
  end

  # Records Stripe's confirmation of a PENDING card refund. Repeating it with
  # the same Stripe refund id returns the refund unchanged.
  def complete_card_refund(db, refund_id:, stripe_refund_id:)
    Resolve.new(db).succeed(refund_id:, stripe_refund_id:)
  end

  # Records that Stripe rejected a PENDING card refund, or that one it had
  # confirmed bounced later, and returns the money to the merchant. Repeating
  # it returns the refund unchanged.
  def fail_card_refund(db, refund_id:, failure_reason:)
    Resolve.new(db).fail(refund_id:, failure_reason:)
  end

  def find!(db, refund_id)
    raise NotFound, "refund #{refund_id} not found" unless Jwallet::Shared::Ids.uuid?(refund_id)

    to_h(db[TABLE].where(id: refund_id).first || raise(NotFound, "refund #{refund_id} not found"))
  end

  def for_payment(db, payment_id)
    return [] unless Jwallet::Shared::Ids.uuid?(payment_id)

    db[TABLE].where(payment_id:).order(:created_at, :id).map { |row| to_h(row) }
  end

  # What is still refundable on a payment, in minor units. PENDING card
  # refunds count as refunded until they fail.
  def remaining(db, payment)
    payment[:amount] - db.from(BY_PAYMENT).where(payment_id: payment[:id], status: %w[PENDING SUCCEEDED]).sum(:amount).to_i
  end

  # How much of a refund of value goes back to the buyer's reward rather than
  # their balance: money first, so a reward never holds up money, and never
  # more money than was paid.
  def reward_share(db, payment, value)
    return 0 if payment[:reward_amount].zero?

    returned = db.from(BY_PAYMENT).where(payment_id: payment[:id], status: %w[PENDING SUCCEEDED])
                 .get { coalesce(sum(amount - reward_amount), 0) }.to_i
    money_left = payment[:amount] - payment[:reward_amount] - returned
    [value - money_left, 0].max
  end

  def to_h(row)
    {
      "id" => row[:id], "payment_id" => row[:payment_id], "order_id" => row[:order_id],
      "amount_minor" => row[:amount], "reward_minor" => row[:reward_amount], "currency" => row[:currency],
      "status" => row[:status], "reason" => row[:reason], "failure_reason" => row[:failure_reason],
      "journal_id" => row[:journal_id], "resolution_journal_id" => row[:resolution_journal_id],
      "stripe_refund_id" => row[:stripe_refund_id]
    }
  end
end
