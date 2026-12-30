# frozen_string_literal: true

module Rewards
  # The visits that many wallet payments in one transaction make, when none of
  # them uses a reward. The same rules as Visit, with every member locked
  # first and everything written at the end: a buyer who pays twice at a shop
  # in one group earns the second time on top of the first.
  #
  # Made inside the transaction's block. locking belongs after the wallets are
  # locked and before the ledger's balances are (core's lock order).
  class Visits
    VISIT = { payment_id: "UUID", merchant_id: "UUID", program_id: "UUID", member_id: "UUID", number: "INT8", paid: "INT8",
              fee_saved: "INT8", stamps: "INT4", earned: "INT8" }.freeze
    MEMBER = %w[UUID INT4 INT8 INT8 STRING].freeze
    BULK = Jwallet::Shared::Bulk

    def initialize(db)
      Jwallet::Shared::Db.require_transaction!(db)
      @db = db
      @members = {}
      @changed = {}
      @rows = []
    end

    # A Bulk::Reading that locks the members there are among these.
    # members: [[merchant_id, buyer_id, currency], ...]
    def locking(members)
      return Jwallet::Shared::Bulk::Reading.of(nil) if members.empty?

      sql = "SELECT m.* FROM #{BULK.rows_sql(@db, %w[UUID UUID STRING],
                                             members.uniq.sort)} INNER LOOKUP JOIN rewards.members AS m " \
            "ON m.merchant_id = v.c0 AND m.buyer_id = v.c1 AND m.currency = v.c2 FOR UPDATE OF m"
      BULK::Reading.of(sql) do |rows|
        rows.each { @members[it.values_at(:merchant_id, :buyer_id, :currency)] = it }
      end
    end

    # What the payments about to be recorded need besides the members already
    # locked, of whom most shops need nothing more.
    # payments: [[merchant row, buyer_id, currency], ...]
    # pending: the shops' pending accounts, {[merchant_id, currency] => id}.
    def prepare(payments, pending:)
      @pending = pending
      @programs = payments.map(&:first).uniq { it[:id] }.to_h { [it[:id], Programs.active(@db, it)] }
      keys = payments.filter_map do |merchant, buyer_id, currency|
        [merchant[:id], buyer_id, currency] if at?(merchant, currency)
      end.uniq
      join(keys - @members.keys)
      shops = keys.map { |merchant_id, _, currency| [merchant_id, currency] }
      @aside = BULK.read(@db,
                         all: Ledger.accounts_for(@db, shops, owner_type: "merchant", purpose: ACCOUNT,
                                                              non_negative: false))[:all]
    end

    # Records what a payment earns and posts what the shop sets aside to book.
    # Returns what the buyer is told, as Visit#record! does, or nil at a shop
    # without rewards.
    def record!(book, merchant:, buyer_id:, currency:, payment_id:, paid:, fee_saved:)
      return unless at?(merchant, currency)

      program = @programs.fetch(merchant[:id])
      key = [merchant[:id], buyer_id, currency]
      member = @members.fetch(key)
      outcome = Terms.outcome(program, stamps: member[:stamps], paid:)
      credit = member[:credit] + outcome[:earned]
      set_aside(book, member, credit, payment_id)
      after = member.merge(stamps: outcome[:stamps], credit:, visits: member[:visits] + 1)
      @members[key] = after
      @changed[member[:id]] = [member[:id], after[:stamps], credit, after[:visits], "#{program[:expiry_months]} months"]
      @rows << [payment_id, merchant[:id], program[:id], member[:id], after[:visits], paid, fee_saved, outcome[:stamp],
                outcome[:earned]]
      { "used" => 0, "earned" => outcome[:earned], "stamps_earned" => outcome[:stamp], "stamps" => outcome[:stamps],
        "credit" => Members.backing(credit) }
    end

    # The statements that keep it all, for Ledger::Book#write!.
    def writes
      [BULK.insert_sql(@db, VISITS, VISIT, @rows), members_sql]
    end

    private

    def at?(merchant, currency) = @programs[merchant[:id]]&.fetch(:currency) == currency

    # Makes the member rows of those who are here for the first time. Whoever
    # else is making one just now is waited for.
    def join(keys)
      return if keys.empty?

      @db[MEMBERS].insert_conflict.import(%i[merchant_id buyer_id currency], keys.sort)
      BULK.read(@db, all: locking(keys))
    end

    def set_aside(book, member, credit, payment_id)
      aside = Members.backing(credit) - Members.backing(member[:credit])
      return if aside.zero?

      merchant_id, currency = member.values_at(:merchant_id, :currency)
      book.post(kind: "reward_earned", reference_type: "payments.payment", reference_id: payment_id, currency:,
                entries: [[@pending.fetch([merchant_id, currency]), -aside],
                          [@aside.fetch([merchant_id, currency]), aside]])
    end

    def members_sql
      return if @changed.empty?

      "UPDATE rewards.members AS m SET stamps = v.c1, credit = v.c2, visits = v.c3, last_visit_at = now(), " \
        "expires_at = now() + v.c4::INTERVAL FROM #{BULK.rows_sql(@db, MEMBER, @changed.values)} WHERE m.id = v.c0"
    end
  end
end
