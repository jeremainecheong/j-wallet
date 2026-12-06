# frozen_string_literal: true

# Disputes (chargebacks). A dispute is a case with its own evidence, deadline
# and disposition, kept in cases.disputes with a timeline in
# cases.dispute_events. Its financial effects are separate records
# (cases.dispute_movements), each with its own ledger journal, so the payment
# the buyer challenged and its journal are never rewritten.
#
# Stripe is the authority on a dispute's status: core applies Stripe's
# dispute object as it arrives (webhook or API response) and derives the money
# from it, so events arriving twice or out of order change nothing.
#
# Each public method opens its own retrying transaction: call it from a
# transport (gRPC, a workflow activity), not from inside another transaction.
module Disputes
  DISPUTES = Sequel[:cases][:disputes]
  EVENTS = Sequel[:cases][:dispute_events]
  MOVEMENTS = Sequel[:cases][:dispute_movements]
  EVENTS_TOPIC = "jwallet.payments.v1"
  REFERENCE_TYPE = "dispute"

  OPEN_STATUSES = %w[WARNING_NEEDS_RESPONSE WARNING_UNDER_REVIEW NEEDS_RESPONSE UNDER_REVIEW].freeze
  RESPONDABLE_STATUSES = %w[WARNING_NEEDS_RESPONSE NEEDS_RESPONSE].freeze
  CLOSED_STATUSES = %w[WARNING_CLOSED WON LOST].freeze
  STATUSES = (OPEN_STATUSES + CLOSED_STATUSES).freeze

  class NotFound < StandardError; end
  class InvalidRequest < StandardError; end
  # The case is in a state that does not allow the action (closed, submitted).
  class InvalidState < StandardError; end

  module_function

  # Applies a Stripe dispute object (from a charge.dispute.* event or an API
  # response): opens the case on first sight, moves its status, and books
  # whatever money the object shows Stripe has withdrawn or reinstated.
  # stripe_event_id may be nil for API responses.
  # Returns the case as a Hash (see #to_h).
  def apply_stripe_dispute(db, dispute:, stripe_event_id: nil, actor: "stripe")
    StripeApply.new(db).call(dispute:, stripe_event_id:, actor:)
  end

  # Why the payments cannot be refunded, or nil: a refund is refused while a
  # dispute is open (the outcome decides where the money goes) and after it
  # was lost (the buyer already has the money back). Stripe refuses these
  # refunds too; refusing here saves a journal and its reversal. Won and
  # warning-closed disputes leave the payment refundable.
  def refund_blocker(db, payment_ids)
    row = db[DISPUTES].where(payment_id: payment_ids, status: OPEN_STATUSES + ["LOST"]).order(:opened_at).first
    return unless row

    if row[:status] == "LOST"
      "payment #{row[:payment_id]} was charged back; the buyer already has the money"
    else
      "payment #{row[:payment_id]} is under dispute; refund it after the dispute closes, or accept the dispute"
    end
  end

  # Replaces the draft evidence (Stripe evidence field names to strings),
  # once per idempotency key, while the case still needs a response.
  def save_evidence(db, actor:, key:, dispute_id:, evidence:)
    Evidence.new(db).save(actor:, key:, dispute_id:, evidence:)
  end

  # Records that the draft evidence was submitted to Stripe, then applies the
  # dispute object Stripe returned.
  def record_submission(db, dispute_id:, actor:, dispute:)
    Evidence.new(db).record_submission(dispute_id:, actor:, dispute:)
  end

  # Records that the merchant accepted (conceded) the dispute, then applies
  # the dispute object Stripe returned from closing it.
  def record_acceptance(db, dispute_id:, actor:, reason:, dispute:)
    Evidence.new(db).record_acceptance(dispute_id:, actor:, reason:, dispute:)
  end

  # Adds a timeline entry that needs no state change (reminders, a missed
  # evidence deadline).
  def note(db, dispute_id:, kind:, actor:, detail: {})
    Jwallet::Shared::Db.transaction(db) do
      find!(db, dispute_id)
      add_event(db, dispute_id:, kind:, actor:, detail:)
    end
    get(db, dispute_id)
  end

  def get(db, dispute_id)
    to_h(db, find!(db, dispute_id))
  end

  # One merchant's cases, newest first. starting_after is the last dispute
  # id of the previous page. Returns [cases as Hashes, has_more].
  def list(db, merchant_id:, limit: 10, starting_after: nil)
    limit = 10 if limit.to_i.zero?
    raise InvalidRequest, "limit must be between 1 and 100" unless limit.between?(1, 100)
    raise InvalidRequest, "merchant_id must be a UUID" unless uuid?(merchant_id)

    scope = db[DISPUTES].where(merchant_id:)
    if starting_after && !starting_after.empty?
      cursor = find!(db, starting_after)
      raise InvalidRequest, "starting_after must be one of this merchant's disputes" unless cursor[:merchant_id] == merchant_id

      scope = scope.where(Sequel.lit("(opened_at, id) < (?, ?)", cursor[:opened_at], cursor[:id]))
    end
    rows = scope.reverse(:opened_at, :id).limit(limit + 1).all
    [rows.first(limit).map { to_h(db, it) }, rows.length > limit]
  end

  def find_by_stripe_id(db, stripe_dispute_id)
    row = db[DISPUTES].where(stripe_dispute_id:).first
    row && to_h(db, row)
  end

  def find!(db, dispute_id, lock: false)
    raise NotFound, "dispute #{dispute_id} not found" unless uuid?(dispute_id)

    dataset = db[DISPUTES].where(id: dispute_id)
    dataset = dataset.for_update if lock
    dataset.first or raise NotFound, "dispute #{dispute_id} not found"
  end

  # The case with its money movements and timeline, JSON-compatible.
  def to_h(db, row)
    {
      "dispute_id" => row[:id], "stripe_dispute_id" => row[:stripe_dispute_id],
      "stripe_charge_id" => row[:stripe_charge_id], "stripe_payment_intent_id" => row[:stripe_payment_intent_id],
      "payment_id" => row[:payment_id], "merchant_id" => row[:merchant_id],
      "amount_minor" => row[:amount], "currency" => row[:currency], "reason" => row[:reason],
      "status" => row[:status], "disposition" => row[:disposition],
      "evidence" => parse_json(row[:evidence]), "evidence_submitted_at" => iso(row[:evidence_submitted_at]),
      "evidence_due_by" => iso(row[:evidence_due_by]), "opened_at" => iso(row[:opened_at]),
      "closed_at" => iso(row[:closed_at]), "movements" => movements(db, row[:id])
    }
  end

  def movements(db, dispute_id)
    db[MOVEMENTS].where(dispute_id:).order(:created_at, :kind).all.map do |m|
      { "kind" => m[:kind], "amount_minor" => m[:amount], "currency" => m[:currency], "journal_id" => m[:journal_id],
        "hold_id" => m[:hold_id] }
    end
  end

  def add_event(db, dispute_id:, kind:, actor:, from_status: nil, to_status: nil, stripe_event_id: nil, detail: {})
    db[EVENTS].insert(dispute_id:, kind:, actor:, from_status:, to_status:, stripe_event_id:,
                      detail: Sequel.cast(JSON.generate(detail), :jsonb))
  end

  def publish(db, row, event_type)
    return unless row[:merchant_id]

    Jwallet::Shared::Outbox.append(
      db, topic: EVENTS_TOPIC, partition_key: row[:id], event_type:,
          payload: { dispute_id: row[:id], merchant_id: row[:merchant_id], payment_id: row[:payment_id],
                     amount_minor: row[:amount], currency: row[:currency], reason: row[:reason], status: row[:status],
                     disposition: row[:disposition], evidence_due_by: row[:evidence_due_by]&.utc&.iso8601 }
    )
  end

  def uuid?(value)
    value.is_a?(String) && value.match?(/\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/)
  end

  def iso(time) = time&.utc&.iso8601

  def parse_json(value)
    value.is_a?(String) ? JSON.parse(value) : value.to_h
  end
end
