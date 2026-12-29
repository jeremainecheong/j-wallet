# frozen_string_literal: true

module Payouts
  # Applies Stripe's evidence to a payout. Each step locks the payout row,
  # checks the transition is allowed, and is a no-op when the same evidence
  # was already applied, so the workflow can retry any step safely.
  #
  # Ledger effects (X = payout amount, F = instant fee, 0 for most payouts):
  #   transfer  stripe_available +X, connect_balances -X
  #   paid      payout_in_transit -(X+F), connect_balances +X, fee_revenue +F
  #   failed    (only after paid) the reverse of paid
  #   downgrade payout_in_transit -F, available +F; F is 0 from then on
  #   release   payout_in_transit -(X+F), available +(X+F), and when a transfer
  #             was made, stripe_available -X, connect_balances +X (the reversal)
  class Transitions
    def initialize(db)
      @db = db
    end

    def record_transfer(payout_id, stripe_transfer_id)
      require_id!(stripe_transfer_id, "tr_")
      change(payout_id) do |payout|
        next if payout[:stripe_transfer_id] == stripe_transfer_id

        same_or_conflict!(payout, :stripe_transfer_id, stripe_transfer_id)
        allowed!(payout, %w[PENDING])
        journal_id = post(payout, "payout_transferred", [[Accounts.stripe_available(@db, payout[:currency]), payout[:amount]],
                                                         [Accounts.connect_balances(@db, payout[:currency]), -payout[:amount]]])
        update(payout, status: "TRANSFERRED", stripe_transfer_id:, transfer_journal_id: journal_id, transferred_at: now)
      end
    end

    def record_payout_sent(payout_id, stripe_payout_id, estimated_arrival)
      require_id!(stripe_payout_id, "po_")
      change(payout_id) do |payout|
        next if payout[:stripe_payout_id] == stripe_payout_id

        same_or_conflict!(payout, :stripe_payout_id, stripe_payout_id)
        allowed!(payout, %w[TRANSFERRED])
        update(payout, stripe_payout_id:, estimated_arrival:)
      end
    end

    def mark_paid(payout_id, stripe_payout_id)
      require_id!(stripe_payout_id, "po_")
      change(payout_id) do |payout|
        next if %w[PAID FAILED RELEASED].include?(payout[:status]) && payout[:stripe_payout_id] == stripe_payout_id

        same_or_conflict!(payout, :stripe_payout_id, stripe_payout_id)
        allowed!(payout, %w[TRANSFERRED])
        journal_id = post(payout, "payout_paid", landing(payout))
        update(payout, status: "PAID", stripe_payout_id:, settle_journal_id: journal_id, paid_at: now)
        event(payout, "payout.paid", stripe_payout_id:)
      end
    end

    def mark_failed(payout_id, failure_code)
      raise InvalidRequest, "failure_code is required" if failure_code.to_s.empty?

      change(payout_id) do |payout|
        next if %w[FAILED RELEASED].include?(payout[:status]) && payout[:failure_code]

        allowed!(payout, %w[PENDING TRANSFERRED PAID])
        fields = { status: "FAILED", failure_code:, failed_at: now }
        if payout[:status] == "PAID"
          fields[:return_journal_id] = post(payout, "payout_returned", landing(payout).map { |account, sum| [account, -sum] })
        end
        update(payout, **fields)
        event(payout, "payout.failed", failure_code:)
      end
    end

    # An instant payout that cannot go instantly carries on as a standard one,
    # for free. stripe_payout_id is the attempt Stripe had accepted, if any:
    # the money is back on the connected account and leaves in a new payout.
    def downgrade(payout_id, failure_code, stripe_payout_id)
      raise InvalidRequest, "failure_code is required" if failure_code.to_s.empty?

      change(payout_id) do |payout|
        next if payout[:requested_method] == "INSTANT" && payout[:method] == "STANDARD"
        raise Conflict, "payout #{payout_id} is not instant" unless payout[:method] == "INSTANT"

        allowed!(payout, %w[PENDING TRANSFERRED])
        same_or_conflict!(payout, :stripe_payout_id, stripe_payout_id)
        update(payout, method: "STANDARD", fee: 0, waived_fee: payout[:fee], waive_journal_id: return_fee(payout),
                       instant_payout_id: stripe_payout_id, instant_failure_code: failure_code, downgraded_at: now,
                       stripe_payout_id: nil, estimated_arrival: nil)
        event(payout, "payout.updated", method: "standard", fee_minor: 0, waived_fee_minor: payout[:fee], failure_code:)
      end
    end

    def release(payout_id, stripe_reversal_id)
      change(payout_id) do |payout|
        next if payout[:status] == "RELEASED"

        entries = release_entries(payout, stripe_reversal_id)
        journal_id = post(payout, "payout_released", entries)
        update(payout, status: "RELEASED", stripe_reversal_id:, release_journal_id: journal_id, released_at: now)
        event(payout, "payout.released", stripe_reversal_id:)
      end
    end

    private

    # Locks the payout row, runs the step and returns the payout as it is
    # after the step.
    def change(payout_id)
      raise NotFound, "payout #{payout_id} not found" unless Jwallet::Shared::Ids.uuid?(payout_id)

      Jwallet::Shared::Db.transaction(@db) do
        payout = @db[PAYOUTS].where(id: payout_id).for_update.first or raise NotFound, "payout #{payout_id} not found"
        yield payout
        Payouts.to_h(@db[PAYOUTS].where(id: payout_id).first)
      end
    end

    def release_entries(payout, stripe_reversal_id)
      currency = payout[:currency]
      amount = payout[:amount]
      back = [[in_transit(payout), -amount - payout[:fee]], [available(payout), amount + payout[:fee]]]
      # Stripe refused the transfer: nothing left the platform, so the money
      # goes straight back (the payout may be FAILED with Stripe's reason).
      if %w[PENDING FAILED].include?(payout[:status]) && payout[:stripe_transfer_id].nil?
        raise InvalidRequest, "a payout with no transfer needs no reversal" if stripe_reversal_id

        return back
      end

      allowed!(payout, %w[FAILED])
      require_id!(stripe_reversal_id, "trr_")
      back + [[Accounts.stripe_available(@db, currency), -amount], [Accounts.connect_balances(@db, currency), amount]]
    end

    # The money reached the bank, and only now is an instant fee earned.
    def landing(payout)
      entries = [[in_transit(payout), -payout[:amount] - payout[:fee]], [connect_balances(payout), payout[:amount]]]
      return entries if payout[:fee].zero?

      entries << [Accounts.fee_revenue(@db, payout[:currency]), payout[:fee]]
    end

    def return_fee(payout)
      post(payout, "payout_fee_returned", [[in_transit(payout), -payout[:fee]], [available(payout), payout[:fee]]])
    end

    def available(payout) = Accounts.available(@db, payout[:merchant_id], payout[:currency])

    def in_transit(payout) = Accounts.in_transit(@db, payout[:merchant_id], payout[:currency])

    def connect_balances(payout) = Accounts.connect_balances(@db, payout[:currency])

    def post(payout, kind, entries)
      Ledger.post(@db, kind:, reference_type: "funds.payout", reference_id: payout[:id], currency: payout[:currency], entries:)
    end

    def update(payout, **fields)
      @db[PAYOUTS].where(id: payout[:id]).update(**fields, updated_at: now)
    end

    def event(payout, type, **extra)
      Jwallet::Shared::Outbox.append(@db, topic: EVENTS_TOPIC, partition_key: payout[:id], event_type: type,
                                          payload: { payout_id: payout[:id], merchant_id: payout[:merchant_id],
                                                     amount_minor: payout[:amount], currency: payout[:currency], **extra })
    end

    def allowed!(payout, statuses)
      return if statuses.include?(payout[:status])

      raise Conflict, "payout #{payout[:id]} is #{payout[:status]}, expected #{statuses.join(' or ')}"
    end

    def same_or_conflict!(payout, column, value)
      return if payout[column].nil? || payout[column] == value

      raise Conflict, "payout #{payout[:id]} already has #{column} #{payout[column]}, not #{value}"
    end

    def require_id!(value, prefix)
      raise InvalidRequest, "expected a Stripe id starting with #{prefix}" unless value.to_s.start_with?(prefix)
    end

    def now = Sequel::CURRENT_TIMESTAMP
  end
end
