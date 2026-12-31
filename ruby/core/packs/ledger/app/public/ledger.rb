# frozen_string_literal: true

# The double-entry ledger: the only place money is recorded.
#
# Every movement is a journal whose postings sum to zero. Postings are never
# changed after commit (UPDATE and DELETE are revoked in the database), and a
# correction is a new journal. Each ledger account has a materialised balance,
# updated in the same transaction as its postings: one row for an account
# that may not go below zero, several (balance_shards) for one that may, so
# payments do not queue on the platform's and merchants' busy accounts.
module Ledger
  ACCOUNTS = Sequel[:ledger][:ledger_accounts]
  BALANCES = Sequel[:ledger][:balances]
  BALANCE_SHARDS = Sequel[:ledger][:balance_shards]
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
  # the transaction that read or opened it commits, and any savepoint around
  # it, so a rolled-back open is never remembered.
  #
  # An id is used from memory only once it is SETTLED seconds old. A
  # transaction that began before the account was committed cannot see it, and
  # would fail on a new shop's first sales; asking the database moves such a
  # transaction forward instead.
  #
  # The database is part of the key: a shop that moved has accounts on two
  # clusters, and the platform's own differ on each.
  module AccountIds
    SETTLED = 10
    @ids = {}
    @lock = Mutex.new

    module_function

    def fetch(db, key)
      id, since = @lock.synchronize { @ids[[db, key]] }
      id if id && now - since >= SETTLED
    end

    def store_after_commit(db, key, id)
      return store(db, key, id) unless db.in_transaction?

      db.after_commit(savepoint: true) { store(db, key, id) }
    end

    def store(db, key, id, since: now) = @lock.synchronize { @ids[[db, key]] ||= [id, since] }
    def clear = @lock.synchronize { @ids.clear }
    def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end

  # What a posting needs to know about an account and that never changes: its
  # currency and whether it has a floor (may not go below zero). Remembered
  # like AccountIds, and forgotten all at once when it grows past MAX, since
  # every wallet that moves money passes through here.
  module AccountRules
    Rule = Data.define(:currency, :floor)
    MAX = 100_000
    @rules = {}
    @lock = Mutex.new

    module_function

    def store(rules)
      @lock.synchronize do
        @rules.clear if @rules.size + rules.size > MAX
        @rules.update(rules)
      end
    end

    # From rows of ledger_accounts. Returns {id => Rule}.
    def learn(rows)
      rows.to_h { [it[:id], Rule.new(currency: it[:currency], floor: it[:non_negative])] }.tap { store(it) }
    end

    # {id => Rule} for the ids that exist.
    def fetch(db, ids)
      known = @lock.synchronize { @rules.slice(*ids) }
      return known if known.size == ids.size

      known.merge(learn(db[ACCOUNTS].where(id: ids - known.keys).select(:id, :currency, :non_negative).all))
    end

    def clear = @lock.synchronize { @rules.clear }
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
  def post(db, kind:, reference_type:, reference_id:, currency:, entries:)
    book = Book.new(db)
    entries = Book.normalise(entries)
    book.hold(entries.map(&:first))
    id = book.post(kind:, reference_type:, reference_id:, currency:, entries:)
    book.write!(also: block_given? ? Array(yield(id)) : [])
    id
  end

  # For recording many journals at once: see Book. Must run inside Db.transaction. Keeps a shard to itself
  # until that ends, because transactions like it follow each other closely.
  def book(db) = Book.new(db, shard: Book::POOL.take(db))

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
    cached = AccountIds.fetch(db, key)
    return cached if cached

    created = db[ACCOUNTS].insert_conflict(target: %i[owner_type owner_id purpose currency]).returning(:id)
                          .insert(**key, non_negative:)
    id = created.empty? ? db[ACCOUNTS].where(key).get(:id) : created.first[:id]
    db[BALANCES].insert(ledger_account_id: id) unless created.empty?
    AccountIds.store_after_commit(db, key, id)
    id
  end

  # account_for for many owners' accounts of one purpose, in one read. owners:
  # [[owner_id, currency], ...]. A Bulk::Reading of {[owner_id, currency] => account id}.
  def accounts_for(db, owners, owner_type:, purpose:, non_negative: true)
    Jwallet::Shared::Db.require_transaction!(db)
    key = ->((owner_id, currency)) { { owner_type:, owner_id:, purpose:, currency: } }
    found = owners.uniq.to_h { [it, AccountIds.fetch(db, key.call(it))] }.compact
    unknown = owners.uniq - found.keys
    return Jwallet::Shared::Bulk::Reading.of(nil) { found } if unknown.empty?

    sql = "SELECT a.id, a.owner_id, a.currency, a.non_negative " \
          "FROM #{Jwallet::Shared::Bulk.rows_sql(db, %w[UUID STRING], unknown)} " \
          "INNER LOOKUP JOIN ledger.ledger_accounts AS a ON a.owner_type = #{db.literal(owner_type)} AND a.owner_id = v.c0 " \
          "AND a.purpose = #{db.literal(purpose)} AND a.currency = v.c1"
    Jwallet::Shared::Bulk::Reading.of(sql) do |rows|
      AccountRules.learn(rows)
      rows.each do |row|
        owner = row.values_at(:owner_id, :currency)
        AccountIds.store_after_commit(db, key.call(owner), found[owner] = row[:id])
      end
      (unknown - found.keys).each { found[it] = account_for(db, **key.call(it), non_negative:) }
      found
    end
  end

  # A platform account from the seed data, for example "test_funding".
  def platform_account(db, purpose, currency)
    key = { owner_type: "platform", owner_id: nil, purpose:, currency: }
    AccountIds.fetch(db, key) || begin
      id = db[ACCOUNTS].where(key).get(:id) or raise UnknownAccount, "no platform account #{purpose} in #{currency}"
      # It came with the seed data, long before any transaction that runs now.
      AccountIds.store(db, key, id, since: 0)
      id
    end
  end

  # A currency the platform can settle: it has platform accounts to post to.
  def supported_currency?(db, currency)
    !platform_account(db, "fee_revenue", currency).nil?
  rescue UnknownAccount
    false
  end

  # What the account holds, in minor units.
  def balance(db, ledger_account_id)
    balances(db, [ledger_account_id])[ledger_account_id] or raise UnknownAccount, ledger_account_id
  end

  # What several accounts hold, from one snapshot: {id => minor units}. The
  # balance row plus any shards, each read by primary key.
  def balances(db, ledger_account_ids)
    return {} if ledger_account_ids.empty?

    parts = [BALANCES, BALANCE_SHARDS].map do |table|
      db[table].where(ledger_account_id: ledger_account_ids).select(:ledger_account_id, :amount)
    end
    parts.reduce { |all, part| all.union(part, all: true, from_self: false) }
         .from_self.group(:ledger_account_id)
         .select_hash(:ledger_account_id, Sequel.cast(Sequel.function(:sum, :amount), :int8).as(:amount))
  end
end
