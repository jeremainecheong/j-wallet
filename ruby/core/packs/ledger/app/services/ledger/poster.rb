# frozen_string_literal: true

require "securerandom"

module Ledger
  # Writes one balanced journal.
  #
  # Concurrency: accounts with a floor (may not go below zero) have their
  # balance rows locked with SELECT ... FOR UPDATE in ledger-account-id order
  # before anything is checked or written. Two journals that touch the same
  # accounts therefore queue on the same locks in the same order and cannot
  # deadlock, and the funds check below sees the balance as it is at commit.
  #
  # Accounts without a floor (platform accounts, merchant pending) need no
  # check, so they are not locked first: the journal adds its amount to one of
  # SHARDS rows picked at random, and two journals wait for each other only
  # when they pick the same row. These are the accounts every payment shares.
  #
  # Anything CockroachDB still cannot order is reported as 40001 and the
  # caller's Db.transaction runs the whole transaction again.
  #
  # Round trips: one statement locks the balances, one writes the journal, its postings, every balance change and any rows
  # the caller writes with it (post's block). Every
  # money movement posts at least one journal, so each round trip saved here
  # is saved on every payment.
  class Poster
    SHARDS = 16

    def initialize(db)
      @db = db
    end

    def post(kind:, reference_type:, reference_id:, currency:, entries:)
      Jwallet::Shared::Db.require_transaction!(@db)
      entries = normalise(entries)
      deltas = entries.each_with_object(Hash.new(0)) { |(account, amount), sum| sum[account] += amount }
      account_ids = deltas.keys.sort

      rules = rules_for(account_ids, currency)
      floored, sharded = account_ids.partition { |id| rules.fetch(id).floor }
      check_funds!(deltas, lock(floored))

      journal_id = SecureRandom.uuid
      also = block_given? ? Array(yield(journal_id)) : []
      write({ id: journal_id, kind:, reference_type:, reference_id: }, entries, currency,
            [balances_sql(deltas.slice(*floored)), shards_sql(deltas.slice(*sharded))].compact, also)
      journal_id
    end

    private

    def normalise(entries)
      entries = entries.map { |account, amount| [account.to_s, Integer(amount)] }
      raise UnbalancedJournal, "a journal needs at least two postings" if entries.size < 2
      raise UnbalancedJournal, "a posting cannot be zero" if entries.any? { |_, amount| amount.zero? }
      raise UnbalancedJournal, "postings sum to #{entries.sum(&:last)}, not zero" unless entries.sum(&:last).zero?

      entries
    end

    # Each account's Rule, after checking they exist and hold the currency.
    def rules_for(ids, currency)
      rules = AccountRules.fetch(@db, ids)
      missing = ids - rules.keys
      raise UnknownAccount, "unknown ledger accounts: #{missing.join(', ')}" if missing.any?

      wrong = ids.reject { |id| rules.fetch(id).currency == currency }
      raise CurrencyMismatch, "accounts #{wrong.join(', ')} are not in #{currency}" if wrong.any?

      rules
    end

    # Locks the balance rows in id order. Returns {id => amount}.
    def lock(ids)
      return {} if ids.empty?

      rows = @db[BALANCES].where(ledger_account_id: ids).order(:ledger_account_id).for_update
                          .select_hash(:ledger_account_id, :amount)
      # A missing row would skip the funds check, so it must never pass quietly.
      raise UnknownAccount, "no balance row for: #{(ids - rows.keys).join(', ')}" unless rows.size == ids.size

      rows
    end

    def check_funds!(deltas, balances)
      balances.each do |account, balance|
        delta = deltas.fetch(account)
        raise InsufficientFunds, account if delta.negative? && (balance + delta).negative?
      end
    end

    # The journal, its postings and the balance changes in one statement:
    # data-modifying CTEs run once each, whether or not the rest reads them.
    def write(journal, entries, currency, changes, also)
      journal_id = journal.fetch(:id)
      postings = @db[POSTINGS].multi_insert_sql(
        %i[journal_id ledger_account_id amount currency],
        entries.map { |account, amount| [journal_id, account, amount, currency] }
      ).first
      statements = [postings, *also, *changes].each_with_index.map { |sql, i| "s#{i} AS (#{sql} RETURNING 1)" }
      @db.run("WITH journal AS (#{@db[JOURNALS].insert_sql(journal)} RETURNING 1),\n#{statements.join(",\n")}\nSELECT 1")
    end

    def balances_sql(deltas)
      changed = deltas.reject { |_, delta| delta.zero? }
      return if changed.empty?

      delta = Sequel.case(changed.to_a, 0, :ledger_account_id)
      @db[BALANCES].where(ledger_account_id: changed.keys)
                   .update_sql(amount: Sequel[:amount] + delta, version: Sequel[:version] + 1,
                               updated_at: Sequel::CURRENT_TIMESTAMP)
    end

    # Blind increments: the row's amount is never read here, only added to.
    def shards_sql(deltas)
      rows = deltas.filter_map { |account, delta| [account, rand(SHARDS), delta] unless delta.zero? }
      return if rows.empty?

      @db[BALANCE_SHARDS]
        .insert_conflict(target: %i[ledger_account_id shard],
                         update: { amount: Sequel[:balance_shards][:amount] + Sequel[:excluded][:amount],
                                   updated_at: Sequel::CURRENT_TIMESTAMP })
        .multi_insert_sql(%i[ledger_account_id shard amount], rows).first
    end
  end
end
