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

      resolve(refund_id, "SUCCEEDED", match: ->(row) { settled_as?(row, stripe_refund_id) }) do |refund, _payment|
        claim_stripe_id!(refund, stripe_refund_id)
        journal_id = post(refund, "card_refund_succeeded", Ledger.platform_account(@db, "stripe_pending", refund[:currency]))
        { resolution_journal_id: journal_id, stripe_refund_id: }
      end
    end

    # refund_in_transit -> merchant pending: the merchant gets the money back
    # and the amount is refundable again.
    #
    # Stripe can also fail a refund it had reported as succeeded, days later,
    # when the buyer's bank sends it back (a closed account or lost card). The
    # money is then in Stripe's balance again, so it moves stripe_pending ->
    # merchant pending in a journal of its own; the success journal stays.
    def fail(refund_id:, failure_reason:)
      resolve(refund_id, "FAILED", from: %w[PENDING SUCCEEDED], match: ->(_row) { true }) do |refund, payment|
        merchant_account = Funds.merchant_pending_account(@db, payment[:merchant_id], refund[:currency])
        reason = failure_reason.to_s[0, REASON_MAX]
        if refund[:status] == "SUCCEEDED"
          source = Ledger.platform_account(@db, "stripe_pending", refund[:currency])
          post(refund, "card_refund_returned", merchant_account, from: source)
          next { failure_reason: reason }
        end
        { resolution_journal_id: post(refund, "card_refund_failed", merchant_account), failure_reason: reason }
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

    # A success report for this Stripe refund is already accounted for: it
    # succeeded, or it has since failed, which is final (webhooks can arrive
    # out of order).
    def settled_as?(refund, stripe_refund_id)
      %w[SUCCEEDED FAILED].include?(refund[:status]) && refund[:stripe_refund_id] == stripe_refund_id
    end

    def resolve(refund_id, status, match:, from: %w[PENDING])
      locked(refund_id) do |refund|
        next Refunds.to_h(refund) if refund[:status] != "PENDING" && !from.include?(refund[:status]) && match.call(refund)
        raise Conflict, "refund #{refund_id} is already #{refund[:status]}" unless from.include?(refund[:status])

        payment = Payments.find!(@db, refund[:payment_id])
        changes = yield(refund, payment)
        @db[TABLE].where(id: refund_id).update(status:, completed_at: Sequel::CURRENT_TIMESTAMP, **changes)
        announce(refund, payment, status)
        Refunds.to_h(@db[TABLE].where(id: refund_id).first)
      end
    end

    def post(refund, kind, destination, from: nil)
      currency = refund[:currency]
      from ||= Ledger.platform_account(@db, "refund_in_transit", currency)
      Ledger.post(@db, kind:, reference_type: "payments.refund", reference_id: refund[:id], currency:,
                       entries: [[from, -refund[:amount]], [destination, refund[:amount]]])
    end

    def announce(refund, payment, status)
      payload = { refund_id: refund[:id], payment_id: refund[:payment_id], order_id: refund[:order_id],
                  merchant_id: payment[:merchant_id], method: "CARD", amount_minor: refund[:amount], currency: refund[:currency] }
      Jwallet::Shared::Outbox.append(@db, topic: EVENTS_TOPIC, partition_key: refund[:order_id],
                                          event_type: "refund.#{status.downcase}", payload:)
    end
  end
end
