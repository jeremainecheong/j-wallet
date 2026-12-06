# frozen_string_literal: true

module Payouts
  # Applies Stripe's evidence to a payout. Each step locks the payout row,
  # checks the transition is allowed, and is a no-op when the same evidence
  # was already applied, so the workflow can retry any step safely.
  #
  # Ledger effects (X = payout amount):
  #   transfer  stripe_available +X, connect_balances -X
  #   paid      payout_in_transit -X, connect_balances +X
  #   failed    (only after paid) connect_balances -X, payout_in_transit +X
  #   release   payout_in_transit -X, available +X, and when a transfer was
  #             made, stripe_available -X, connect_balances +X (the reversal)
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

    def record_payout_sent(payout_id, stripe_payout_id)
      require_id!(stripe_payout_id, "po_")
      change(payout_id) do |payout|
        next if payout[:stripe_payout_id] == stripe_payout_id

        same_or_conflict!(payout, :stripe_payout_id, stripe_payout_id)
        allowed!(payout, %w[TRANSFERRED])
        update(payout, stripe_payout_id:)
      end
    end

    def mark_paid(payout_id, stripe_payout_id)
      require_id!(stripe_payout_id, "po_")
      change(payout_id) do |payout|
        next if %w[PAID FAILED RELEASED].include?(payout[:status]) && payout[:stripe_payout_id] == stripe_payout_id

        same_or_conflict!(payout, :stripe_payout_id, stripe_payout_id)
        allowed!(payout, %w[TRANSFERRED])
        journal_id = post(payout, "payout_paid",
                          [[in_transit(payout), -payout[:amount]], [connect_balances(payout), payout[:amount]]])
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
          fields[:return_journal_id] = post(payout, "payout_returned", [[connect_balances(payout), -payout[:amount]],
                                                                        [in_transit(payout), payout[:amount]]])
        end
        update(payout, **fields)
        event(payout, "payout.failed", failure_code:)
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
      back = [[Accounts.in_transit(@db, payout[:merchant_id], currency), -amount],
              [Accounts.available(@db, payout[:merchant_id], currency), amount]]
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
