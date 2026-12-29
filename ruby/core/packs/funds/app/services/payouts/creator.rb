# frozen_string_literal: true

require "securerandom"

module Payouts
  # Creates a payout: claims the merchant's unclaimed available postings and
  # moves their sum to payout_in_transit in one journal, in one transaction.
  #
  # Lock order matches the rest of core: merchant (shared) -> ledger
  # balances (exclusive, by account id, inside Ledger.post). The claim reads
  # the postings and inserts payout_items in the same SERIALIZABLE
  # transaction, so a posting made concurrently either commits first and is
  # claimed, or makes this transaction retry.
  class Creator
    OPERATION = "payouts.create"

    def initialize(db)
      @db = db
    end

    def call(actor:, key:, merchant_id:, currency:, minimum:)
      raise InvalidRequest, "minimum must be positive" unless minimum.is_a?(Integer) && minimum.positive?
      raise InvalidRequest, "merchant_id must be a UUID" unless Jwallet::Shared::Ids.uuid?(merchant_id)

      result = Jwallet::Shared::Db.transaction(@db) do
        Idempotency.run(@db, actor:, operation: OPERATION, key:, params: { merchant_id:, currency:, minimum: }) do
          create(merchant_id, currency, minimum, key)
        end
      end
      # A replay's stored response is the payout as it was created. The caller
      # acts on its status (a PENDING payout gets a transfer), so answer with
      # the payout as it is now.
      result["payout_id"] ? Payouts.to_h(Payouts.find!(@db, result["payout_id"])) : result
    end

    private

    def create(merchant_id, currency, minimum, workflow_id)
      Merchants.lock_active!(@db, merchant_id)
      destination = Payouts.destination_lookup.call(@db, merchant_id)
      return skipped("no connected account") unless destination
      return skipped("not eligible: #{Array(destination[:reasons]).join(', ')}") unless destination[:eligible]

      available = Accounts.available(@db, merchant_id, currency)
      components = unclaimed(available)
      amount = components.sum { |c| c[:amount] }
      check_matches_balance!(available, amount)
      return skipped("available #{amount} is below the minimum #{minimum}") if amount < minimum

      insert({ merchant_id:, currency:, stripe_account_id: destination[:stripe_account_id], amount:, workflow_id: }, available,
             components)
    end

    def insert(payout, available, components)
      merchant_id, currency, amount = payout.values_at(:merchant_id, :currency, :amount)
      payout_id = SecureRandom.uuid
      journal_id = Ledger.post(@db, kind: "payout_initiated", reference_type: "funds.payout", reference_id: payout_id, currency:,
                                    entries: [[available, -amount], [Accounts.in_transit(@db, merchant_id, currency), amount]])
      @db[PAYOUTS].insert(**payout, id: payout_id, component_count: components.size, journal_id:)
      @db[ITEMS].multi_insert(components.map do |c|
        { posting_id: c[:id], payout_id:, journal_id: c[:journal_id], amount: c[:amount] }
      end)
      Jwallet::Shared::Outbox.append(@db, topic: EVENTS_TOPIC, partition_key: payout_id, event_type: "payout.created",
                                          payload: { payout_id:, merchant_id:, amount_minor: amount, currency:,
                                                     component_count: components.size, journal_id: })
      Payouts.to_h(@db[PAYOUTS].where(id: payout_id).first)
    end

    # Every posting on the available account that no payout has claimed,
    # except payout initiations themselves. A release back from a failed
    # payout is a component again, so it is paid out next time.
    #
    # Each payout's amount is the sum of what it claims, so the unclaimed sum
    # always equals the available balance; a mismatch is a ledger bug.
    def unclaimed(available)
      @db.from(Ledger::POSTINGS.as(:p))
         .join(Ledger::JOURNALS, { id: Sequel[:p][:journal_id] }, table_alias: :j)
         .left_join(ITEMS, { posting_id: Sequel[:p][:id] }, table_alias: :i)
         .where(Sequel[:p][:ledger_account_id] => available, Sequel[:i][:posting_id] => nil)
         .exclude(Sequel[:j][:kind] => "payout_initiated")
         .select(Sequel[:p][:id], Sequel[:p][:journal_id], Sequel[:p][:amount])
         .order(Sequel[:p][:created_at], Sequel[:p][:id]).all
    end

    def check_matches_balance!(available, amount)
      balance = Ledger.balance(@db, available)
      return if balance == amount

      raise Error, "unclaimed available postings sum to #{amount} but the balance is #{balance}"
    end

    def skipped(reason) = { "payout_id" => nil, "reason" => reason }
  end
end
