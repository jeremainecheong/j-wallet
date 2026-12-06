# frozen_string_literal: true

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
  class Poster
    def initialize(db)
      @db = db
    end

    def post(kind:, reference_type:, reference_id:, currency:, entries:)
      Jwallet::Shared::Db.require_transaction!(@db)
      entries = normalise(entries)
      deltas = entries.each_with_object(Hash.new(0)) { |(account, amount), sum| sum[account] += amount }
      account_ids = deltas.keys.sort

      accounts = load_accounts(account_ids, currency)
      balances = lock_balances(account_ids)
      check_funds!(deltas, accounts, balances)

      journal_id = @db[JOURNALS].returning(:id).insert(kind:, reference_type:, reference_id:).first[:id]
      @db[POSTINGS].multi_insert(entries.map do |account, amount|
        { journal_id:, ledger_account_id: account, amount:, currency: }
      end)
      account_ids.each { |account| apply(account, deltas[account]) }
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

    def load_accounts(ids, currency)
      accounts = @db[ACCOUNTS].where(id: ids).select_hash(:id, %i[currency non_negative])
      missing = ids - accounts.keys
      raise UnknownAccount, "unknown ledger accounts: #{missing.join(', ')}" if missing.any?

      wrong = accounts.reject { |_, (account_currency, _)| account_currency == currency }
      raise CurrencyMismatch, "accounts #{wrong.keys.join(', ')} are not in #{currency}" if wrong.any?

      accounts
    end

    def lock_balances(ids)
      @db[BALANCES].where(ledger_account_id: ids).order(:ledger_account_id).for_update.select_hash(:ledger_account_id, :amount)
    end

    def check_funds!(deltas, accounts, balances)
      deltas.each do |account, delta|
        _, non_negative = accounts.fetch(account)
        raise InsufficientFunds, account if non_negative && delta.negative? && (balances.fetch(account) + delta).negative?
      end
    end

    def apply(account, delta)
      return if delta.zero?

      @db[BALANCES].where(ledger_account_id: account)
                   .update(amount: Sequel[:amount] + delta, version: Sequel[:version] + 1, updated_at: Sequel::CURRENT_TIMESTAMP)
    end
  end
end
