# frozen_string_literal: true

require "securerandom"

module Payouts
  # Takes a gross amount from a merchant's available balance into a new payout.
  # Runs inside the caller's transaction.
  #
  # The payout claims whole postings until they cover the amount: everything
  # taken off the balance (holds), then what came in, oldest first. What the
  # last one holds beyond the amount goes straight back to the available
  # account as a posting of its own (`remainder`), for a later payout to
  # claim, so each payout still names the money it was made of.
  class Claim
    Unclaimed = Data.define(:components) do
      def total = components.sum { it[:amount] }

      # The components that cover gross, and what they hold beyond it. With
      # every debit in, that sum is never more than the balance.
      def covering(gross)
        debits, credits = components.partition { it[:amount].negative? }
        sum = debits.sum { it[:amount] }
        size = credits.index { (sum += it[:amount]) >= gross } or raise Error, "unclaimed postings cover less than #{gross}"
        [debits + credits.first(size + 1), sum - gross]
      end
    end

    def initialize(db, merchant_id:, currency:)
      @db = db
      @merchant_id = merchant_id
      @currency = currency
    end

    def available = @available ||= Accounts.available(@db, @merchant_id, @currency)

    # Every posting on the available account that no payout has claimed,
    # except payout initiations themselves. A release back from a failed
    # payout is a component again, so it is paid out next time.
    #
    # Each payout takes what it claims, less the remainder it puts back, so
    # the unclaimed sum always equals the available balance; a mismatch is a
    # ledger bug.
    def unclaimed
      @unclaimed ||= Unclaimed.new(components: read).tap do |found|
        balance = Ledger.balance(@db, available)
        raise Error, "unclaimed available postings sum to #{found.total} but the balance is #{balance}" if balance != found.total
      end
    end

    # What may leave now: a shop that owes the platform (its pending balance is
    # below zero after a dispute fee or a late refund) keeps that much back.
    def payable = [unclaimed.total - Payouts.owed(@db, @merchant_id, @currency), 0].max

    # fields: the payout's own columns. gross covers amount and fee.
    def take(gross:, fee:, **fields)
      components, remainder = unclaimed.covering(gross)
      id = Jwallet::Shared::Ids.fresh
      in_transit = Accounts.in_transit(@db, @merchant_id, @currency)
      journal_id = post(id, "payout_initiated", [[available, -gross - remainder], [in_transit, gross + remainder]])
      back = post(id, "payout_remainder", [[in_transit, -remainder], [available, remainder]]) if remainder.positive?
      @db[PAYOUTS].insert(**fields, id:, merchant_id: @merchant_id, currency: @currency, amount: gross - fee, fee:, remainder:,
                                    remainder_journal_id: back, component_count: components.size, journal_id:)
      items = components.map { { posting_id: it[:id], payout_id: id, journal_id: it[:journal_id], amount: it[:amount] } }
      @db[ITEMS].multi_insert(items)
      announce(id, gross - fee, fee, components.size, journal_id)
      Payouts.to_h(@db[PAYOUTS].where(id:).first)
    end

    private

    def read
      @db.from(Ledger::POSTINGS.as(:p))
         .join(Ledger::JOURNALS, { id: Sequel[:p][:journal_id] }, table_alias: :j)
         .left_join(ITEMS, { posting_id: Sequel[:p][:id] }, table_alias: :i)
         .where(Sequel[:p][:ledger_account_id] => available, Sequel[:i][:posting_id] => nil)
         .exclude(Sequel[:j][:kind] => "payout_initiated")
         .select(Sequel[:p][:id], Sequel[:p][:journal_id], Sequel[:p][:amount])
         .order(Sequel[:p][:created_at], Sequel[:p][:id]).all
    end

    def post(id, kind, entries)
      Ledger.post(@db, kind:, reference_type: "funds.payout", reference_id: id, currency: @currency, entries:)
    end

    def announce(id, amount, fee, component_count, journal_id)
      Jwallet::Shared::Outbox.append(@db, topic: EVENTS_TOPIC, partition_key: id, event_type: "payout.created",
                                          payload: { payout_id: id, merchant_id: @merchant_id, amount_minor: amount,
                                                     fee_minor: fee, currency: @currency, component_count:, journal_id: })
    end
  end
end
