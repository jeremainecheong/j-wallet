# frozen_string_literal: true

require "json"
require "securerandom"

module Disputes
  # Applies one Stripe dispute object in one transaction: opens or locks the
  # case, moves its status, books the money the object shows, and writes the
  # timeline entry and outbox event.
  #
  # Lock order: dispute row (exclusive), then whatever Funds and Ledger lock
  # (hold row, then ledger balances by id).
  class StripeApply
    # Stripe only moves a dispute forward; a stale object (an older event
    # delivered late) must not move it back.
    RANK = {
      "WARNING_NEEDS_RESPONSE" => 0, "WARNING_UNDER_REVIEW" => 1, "NEEDS_RESPONSE" => 2, "UNDER_REVIEW" => 3,
      "WARNING_CLOSED" => 4, "WON" => 4, "LOST" => 4
    }.freeze

    def initialize(db)
      @db = db
    end

    def call(dispute:, stripe_event_id:, actor:)
      object = StripeObject.new(dispute)
      dispute_id = Jwallet::Shared::Db.transaction(@db) do
        row, opened = open_or_lock(object)
        next row[:id] if already_applied?(row, stripe_event_id)

        row = match_late(row, object, actor:) unless opened

        row = transition(row, object, stripe_event_id:, actor:, opened:)
        Effects.new(@db).apply(row, object)
        row[:id]
      end
      Disputes.get(@db, dispute_id)
    end

    private

    def open_or_lock(object)
      payment = Payments::CardPayments.card_payment_for_intent(@db, object.payment_intent_id) if object.payment_intent_id
      inserted = @db[DISPUTES].insert_conflict(target: :stripe_dispute_id).returning(:id).insert(
        id: SecureRandom.uuid, stripe_dispute_id: object.id, stripe_charge_id: object.charge_id,
        stripe_payment_intent_id: object.payment_intent_id, payment_id: payment&.fetch("payment_id"),
        merchant_id: payment&.fetch("merchant_id"), amount: object.amount, currency: object.currency,
        reason: object.reason, status: object.status, evidence_due_by: object.evidence_due_by,
        stripe_object: Sequel.cast(JSON.generate(object.raw), :jsonb), opened_at: object.created_at
      )
      [@db[DISPUTES].where(stripe_dispute_id: object.id).for_update.first, inserted.any?]
    end

    # A dispute can reach core before the capture it challenges (Stripe's
    # webhook beats the payment workflow recording the capture), so it opens
    # unmatched and the platform would bear it. Each later event or poll
    # tries the match again; once found, the case belongs to the merchant and
    # the next effects hold the merchant's funds. A fee already booked against
    # the platform stays there. The merchant gets dispute.created then.
    def match_late(row, object, actor:)
      return row if row[:merchant_id] || object.payment_intent_id.nil?

      payment = Payments::CardPayments.card_payment_for_intent(@db, object.payment_intent_id)
      return row unless payment

      @db[DISPUTES].where(id: row[:id]).update(payment_id: payment.fetch("payment_id"), merchant_id: payment.fetch("merchant_id"))
      Disputes.add_event(@db, dispute_id: row[:id], kind: "matched", actor:,
                              detail: { payment_id: payment.fetch("payment_id"), merchant_id: payment.fetch("merchant_id") })
      matched = @db[DISPUTES].where(id: row[:id]).first
      # The merchant never heard of the case while it was unmatched.
      Disputes.publish(@db, matched, "dispute.created")
      matched
    end

    def already_applied?(row, stripe_event_id)
      stripe_event_id && !@db[EVENTS].where(dispute_id: row[:id], stripe_event_id:).empty?
    end

    def next_status(current, incoming)
      return current if CLOSED_STATUSES.include?(current)

      RANK.fetch(incoming) >= RANK.fetch(current) ? incoming : current
    end

    def transition(row, object, stripe_event_id:, actor:, opened:)
      status = opened ? object.status : next_status(row[:status], object.status)
      changes = {
        status:, amount: object.amount, reason: object.reason, evidence_due_by: object.evidence_due_by,
        stripe_object: Sequel.cast(JSON.generate(object.raw), :jsonb), updated_at: Sequel::CURRENT_TIMESTAMP
      }
      if CLOSED_STATUSES.include?(status) && row[:closed_at].nil?
        changes[:closed_at] = Sequel::CURRENT_TIMESTAMP
        changes[:disposition] = row[:disposition] || status
      end
      @db[DISPUTES].where(id: row[:id]).update(changes)
      Disputes.add_event(@db, dispute_id: row[:id], kind: opened ? "opened" : "stripe_update", actor:,
                              from_status: opened ? nil : row[:status], to_status: status, stripe_event_id:,
                              detail: { stripe_status: object.raw["status"] })
      updated = @db[DISPUTES].where(id: row[:id]).first
      publish_change(updated, opened:, before: row[:status])
      updated
    end

    def publish_change(row, opened:, before:)
      if opened
        Disputes.publish(@db, row, "dispute.created")
      elsif CLOSED_STATUSES.include?(row[:status]) && !CLOSED_STATUSES.include?(before)
        Disputes.publish(@db, row, "dispute.closed")
      elsif row[:status] != before
        Disputes.publish(@db, row, "dispute.updated")
      end
    end
  end
end
