# frozen_string_literal: true

require "securerandom"

module Ledger
  # Writes one balanced journal.
  #
  # Concurrency: the balance rows of every account involved are locked with
  # SELECT ... FOR UPDATE in ledger-account-id order before anything is
  # checked or written. Two journals that touch the same accounts therefore
  # queue on the same locks in the same order and cannot deadlock, and the
  # funds check below sees the balance as it is at commit. Anything
  # CockroachDB still cannot order is reported as 40001 and the caller's
  # Db.transaction runs the whole transaction again.
  #
  # Round trips: one statement locks the balances and reads the accounts,
  # one writes the journal, its postings, every balance change and any rows
  # the caller writes with it (post's block). Every
  # money movement posts at least one journal, so each round trip saved here
  # is saved on every payment.
  class Poster
    def initialize(db)
      @db = db
    end

    def post(kind:, reference_type:, reference_id:, currency:, entries:)
      Jwallet::Shared::Db.require_transaction!(@db)
      entries = normalise(entries)
      deltas = entries.each_with_object(Hash.new(0)) { |(account, amount), sum| sum[account] += amount }
      account_ids = deltas.keys.sort

      accounts, balances = lock(account_ids, currency)
      check_funds!(deltas, accounts, balances)

      journal_id = SecureRandom.uuid
      also = block_given? ? Array(yield(journal_id)) : []
      write({ id: journal_id, kind:, reference_type:, reference_id: }, entries, currency, deltas, also)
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

    # Locks the balance rows in id order and reads each account's currency
    # and overdraft rule, in one statement. Returns [accounts, balances].
    def lock(ids, currency)
      rows = locked_rows(ids)
      missing = ids - rows.map { |row| row[:ledger_account_id] }
      raise UnknownAccount, "unknown ledger accounts: #{missing.join(', ')}" if missing.any?

      wrong = rows.reject { |row| row[:currency] == currency }.map { |row| row[:ledger_account_id] }
      raise CurrencyMismatch, "accounts #{wrong.join(', ')} are not in #{currency}" if wrong.any?

      [rows.to_h { |row| [row[:ledger_account_id], [row[:currency], row[:non_negative]]] },
       rows.to_h { |row| [row[:ledger_account_id], row[:amount]] }]
    end

    def locked_rows(ids)
      @db[BALANCES].join(ACCOUNTS, id: :ledger_account_id)
                   .where(ledger_account_id: ids).order(:ledger_account_id)
                   .lock_style("FOR UPDATE OF balances")
                   .select(Sequel[:balances][:ledger_account_id], Sequel[:balances][:amount],
                           Sequel[:ledger_accounts][:currency], Sequel[:ledger_accounts][:non_negative])
                   .all
    end

    def check_funds!(deltas, accounts, balances)
      deltas.each do |account, delta|
        _, non_negative = accounts.fetch(account)
        raise InsufficientFunds, account if non_negative && delta.negative? && (balances.fetch(account) + delta).negative?
      end
    end

    # The journal, its postings and the balance changes in one statement:
    # data-modifying CTEs run once each, whether or not the rest reads them.
    def write(journal, entries, currency, deltas, also)
      journal_id = journal.fetch(:id)
      changed = deltas.reject { |_, delta| delta.zero? }
      journal_sql = @db[JOURNALS].insert_sql(journal)
      postings_sql = @db[POSTINGS].multi_insert_sql(
        %i[journal_id ledger_account_id amount currency],
        entries.map { |account, amount| [journal_id, account, amount, currency] }
      ).first
      extra = also.each_with_index.map { |sql, i| ",\n     also_#{i} AS (#{sql} RETURNING 1)" }.join
      @db.run(<<~SQL)
        WITH journal AS (#{journal_sql} RETURNING id),
             postings AS (#{postings_sql} RETURNING id)#{extra}
        #{balances_sql(changed)}
      SQL
    end

    def balances_sql(changed)
      return "SELECT 1" if changed.empty?

      delta = Sequel.case(changed.to_a, 0, :ledger_account_id)
      @db[BALANCES].where(ledger_account_id: changed.keys)
                   .update_sql(amount: Sequel[:amount] + delta, version: Sequel[:version] + 1,
                               updated_at: Sequel::CURRENT_TIMESTAMP)
    end
  end
end
