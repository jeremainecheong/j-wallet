# frozen_string_literal: true

# The double-entry ledger: the only place money is recorded.
#
# Every movement is a journal whose postings sum to zero. Postings are never
# changed after commit (UPDATE and DELETE are revoked in the database), and a
# correction is a new journal. Each ledger account has a materialised balance,
# updated in the same transaction as its postings.
module Ledger
  ACCOUNTS = Sequel[:ledger][:ledger_accounts]
  BALANCES = Sequel[:ledger][:balances]
  JOURNALS = Sequel[:ledger][:journals]
  POSTINGS = Sequel[:ledger][:postings]

  class Error < StandardError; end
  class UnbalancedJournal < Error; end
  class UnknownAccount < Error; end
  class CurrencyMismatch < Error; end

  # A posting would take an account that may not go negative below zero.
  class InsufficientFunds < Error
    attr_reader :ledger_account_id

    def initialize(ledger_account_id)
      @ledger_account_id = ledger_account_id
      super("insufficient funds in ledger account #{ledger_account_id}")
    end
  end

  # Ledger accounts are never deleted and their identifying columns never
  # change, so an account id, once committed, can be remembered for the life
  # of the process. Payments look up the same merchant and platform accounts
  # on every request; this saves those reads. An id is remembered only after
  # the transaction that read or opened it commits, so a rolled-back open is
  # never remembered.
  module AccountIds
    @ids = {}
    @lock = Mutex.new

    module_function

    def fetch(key) = @lock.synchronize { @ids[key] }

    def store_after_commit(db, key, id)
      return store(key, id) unless db.in_transaction?

      db.after_commit { store(key, id) }
    end

    def store(key, id) = @lock.synchronize { @ids[key] = id }
    def clear = @lock.synchronize { @ids.clear }
  end

  module_function

  # Records one journal and updates the balances it touches. Must run inside
  # Db.transaction, so it commits or rolls back with the caller's work.
  #
  # entries: [[ledger_account_id, signed_amount_minor], ...], summing to zero.
  # Returns the journal id.
  #
  # An optional block receives the new journal id and returns INSERT
  # statements (SQL strings, e.g. Dataset#insert_sql) for rows that belong to
  # the journal, such as the business record and its outbox event. They are
  # written in the same statement as the journal, saving a round trip each.
  def post(db, kind:, reference_type:, reference_id:, currency:, entries:, &with)
    Poster.new(db).post(kind:, reference_type:, reference_id:, currency:, entries:, &with)
  end

  # Opens a ledger account with a zero balance. Must run inside Db.transaction.
  def open_account(db, owner_type:, owner_id:, purpose:, currency:, non_negative: true)
    Jwallet::Shared::Db.require_transaction!(db)
    id = db[ACCOUNTS].returning(:id).insert(owner_type:, owner_id:, purpose:, currency:, non_negative:).first[:id]
    db[BALANCES].insert(ledger_account_id: id)
    id
  end

  # Returns the account for (owner, purpose, currency), opening it with a zero
  # balance the first time. Claims with INSERT ... ON CONFLICT DO NOTHING, so
  # concurrent first uses do not abort each other's transactions. Must run
  # inside Db.transaction.
  def account_for(db, owner_type:, owner_id:, purpose:, currency:, non_negative: true)
    Jwallet::Shared::Db.require_transaction!(db)
    key = { owner_type:, owner_id:, purpose:, currency: }
    cached = AccountIds.fetch(key)
    return cached if cached

    created = db[ACCOUNTS].insert_conflict(target: %i[owner_type owner_id purpose currency]).returning(:id)
                          .insert(**key, non_negative:)
    id = created.empty? ? db[ACCOUNTS].where(key).get(:id) : created.first[:id]
    db[BALANCES].insert(ledger_account_id: id) unless created.empty?
    AccountIds.store_after_commit(db, key, id)
    id
  end

  # A platform account from the seed data, for example "test_funding".
  def platform_account(db, purpose, currency)
    key = { owner_type: "platform", owner_id: nil, purpose:, currency: }
    AccountIds.fetch(key) || begin
      id = db[ACCOUNTS].where(key).get(:id) or raise UnknownAccount, "no platform account #{purpose} in #{currency}"
      AccountIds.store_after_commit(db, key, id)
      id
    end
  end

  # A currency the platform can settle: it has platform accounts to post to.
  def supported_currency?(db, currency)
    !db[ACCOUNTS].where(owner_type: "platform", owner_id: nil, purpose: "fee_revenue", currency:).empty?
  end

  def balance(db, ledger_account_id)
    db[BALANCES].where(ledger_account_id:).get(:amount) or raise UnknownAccount, ledger_account_id
  end
end
