# frozen_string_literal: true

module Refunds
  # Records Stripe's outcome for a PENDING card refund in one transaction,
  # under an exclusive lock on the refund row, so a workflow retry and a
  # webhook reporting the same outcome cannot both post a journal.
  class Resolve
    def initialize(db)
      @db = db
    end

    # Stores Stripe's re_ id on a PENDING refund as soon as Stripe returns it,
    # before the outcome is known, so reconciliation can match the balance
    # transaction Stripe creates at once. Repeating it is a no-op.
    def attach(refund_id:, stripe_refund_id:)
      raise InvalidRequest, "stripe_refund_id is required" if stripe_refund_id.to_s.empty?

      locked(refund_id) do |refund|
        next Refunds.to_h(refund) if refund[:stripe_refund_id] == stripe_refund_id
        raise Conflict, "refund #{refund_id} is already #{refund[:status]}" unless refund[:status] == "PENDING"

        claim_stripe_id!(refund, stripe_refund_id)
        @db[TABLE].where(id: refund_id).update(stripe_refund_id:)
        Refunds.to_h(@db[TABLE].where(id: refund_id).first)
      end
    end

    # refund_in_transit -> stripe_pending: the money has left the platform's
    # Stripe balance (mirrors the capture, which debited stripe_pending).
    def succeed(refund_id:, stripe_refund_id:)
      raise InvalidRequest, "stripe_refund_id is required" if stripe_refund_id.to_s.empty?

      # The same Stripe refund already failed: failed is its last state, so
      # this is an older report arriving late.
      stale = ->(row) { row[:status] == "FAILED" && row[:stripe_refund_id] == stripe_refund_id }
      resolve(refund_id, "SUCCEEDED", match: ->(row) { row[:stripe_refund_id] == stripe_refund_id }, stale:) do |refund, _payment|
        claim_stripe_id!(refund, stripe_refund_id)
        journal_id = post(refund, "card_refund_succeeded", Ledger.platform_account(@db, "stripe_pending", refund[:currency]))
        { resolution_journal_id: journal_id, stripe_refund_id: }
      end
    end

    # The merchant gets the money back and the amount is refundable again.
    #
    # Usually from refund_in_transit. A refund that had already succeeded can
    # still bounce days later (Stripe: the buyer's bank returned it, and the
    # money is back in our Stripe balance), so then from stripe_pending, in a
    # journal of its own beside the one that recorded the success.
    def fail(refund_id:, failure_reason:)
      resolve(refund_id, "FAILED", match: ->(_row) { true }, from: %w[PENDING SUCCEEDED]) do |refund, payment|
        merchant_account = Funds.merchant_pending_account(@db, payment[:merchant_id], refund[:currency])
        rewards = Rewards.return!(@db, payment[:order_id])
        journal = if refund[:status] == "SUCCEEDED"
                    { return_journal_id: post(refund, "card_refund_returned", merchant_account, source: "stripe_pending") }
                  else
                    { resolution_journal_id: post(refund, "card_refund_failed", merchant_account) }
                  end
        rewards&.refund_failed!(refund_id:, money: refund[:amount])
        Prepaid.sale(@db, refund[:order_id]).restore!(refund[:prepaid_cut], refund_id:) if refund[:prepaid_cut].positive?
        { **journal, failure_reason: failure_reason.to_s[0, REASON_MAX] }
      end
    end

    private

    def locked(refund_id)
      raise NotFound, "refund #{refund_id} not found" unless Jwallet::Shared::Ids.uuid?(refund_id)

      Jwallet::Shared::Db.transaction(@db) do
        refund = @db[TABLE].where(id: refund_id).for_update.first or raise NotFound, "refund #{refund_id} not found"
        yield refund
      end
    end

    # A refund keeps the first Stripe id it is given, and a Stripe id belongs
    # to one refund only.
    def claim_stripe_id!(refund, stripe_refund_id)
      if refund[:stripe_refund_id] && refund[:stripe_refund_id] != stripe_refund_id
        raise Conflict, "refund #{refund[:id]} is already Stripe refund #{refund[:stripe_refund_id]}"
      end
      return unless @db[TABLE].where(stripe_refund_id:).exclude(id: refund[:id]).any?

      raise Conflict, "Stripe refund #{stripe_refund_id} already belongs to another refund"
    end

    def resolve(refund_id, status, match:, stale: ->(_row) { false }, from: %w[PENDING])
      locked(refund_id) do |refund|
        next Refunds.to_h(refund) if (refund[:status] == status && match.call(refund)) || stale.call(refund)
        raise Conflict, "refund #{refund_id} is already #{refund[:status]}" unless from.include?(refund[:status])

        payment = Payments.find!(@db, refund[:payment_id])
        changes = yield(refund, payment)
        @db[TABLE].where(id: refund_id).update(status:, completed_at: Sequel::CURRENT_TIMESTAMP, **changes)
        announce(refund, payment, status)
        Refunds.to_h(@db[TABLE].where(id: refund_id).first)
      end
    end

    def post(refund, kind, destination, source: "refund_in_transit")
      currency = refund[:currency]
      Ledger.post(@db, kind:, reference_type: "payments.refund", reference_id: refund[:id], currency:,
                       entries: [[Ledger.platform_account(@db, source, currency), -refund[:amount]],
                                 [destination, refund[:amount]]])
    end

    def announce(refund, payment, status)
      payload = { refund_id: refund[:id], payment_id: refund[:payment_id], order_id: refund[:order_id],
                  merchant_id: payment[:merchant_id], method: "CARD", amount_minor: refund[:amount], currency: refund[:currency] }
      Jwallet::Shared::Outbox.append(@db, topic: EVENTS_TOPIC, partition_key: refund[:order_id],
                                          event_type: "refund.#{status.downcase}", payload:)
    end
  end
end
