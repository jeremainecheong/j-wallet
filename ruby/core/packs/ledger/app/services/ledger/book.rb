# frozen_string_literal: true

require "securerandom"

module Ledger
  # Balanced journals to be written together, in one statement at the end.
  #
  #   book = Ledger.book(db)
  #   book.hold(account_ids)                     # locks what may not go below zero
  #   id = book.post(kind:, ..., entries:)       # checks, and writes nothing yet
  #   book.write!(also: [insert_sql, ...])
  #
  # Concurrency: accounts with a floor (may not go below zero) have their
  # balance rows locked with SELECT ... FOR UPDATE in ledger-account-id order
  # before anything is checked or written. Two books that touch the same
  # accounts therefore queue on the same locks in the same order and cannot
  # deadlock. Each post is checked against the locked balance as the posts
  # before it leave it, so the funds check sees the balance as it is at commit.
  # Call hold once: a second call would take locks out of order.
  #
  # Accounts without a floor (platform accounts, merchant pending) need no
  # check, so they are not locked first: each has SHARDS rows, and the book adds
  # to the same one, picked at random, of every account. So two books wait for
  # each other only when they pick the same number, however many accounts they
  # share. These are the accounts every payment shares. Books for many payments
  # come from ShardPool, which sees to it that they rarely have the same.
  #
  # Anything CockroachDB still cannot order is reported as 40001 and the
  # caller's Db.transaction runs the whole transaction again, so a book must be
  # made inside the transaction's block, never outside it.
  class Book
    SHARDS = 16
    MOST_LINES = 0x10000 # see line_id
    POOL = ShardPool.new(SHARDS)
    BULK = Jwallet::Shared::Bulk
    JOURNAL = { id: "UUID", kind: "STRING", reference_type: "STRING", reference_id: "UUID" }.freeze
    POSTING = { id: "UUID", journal_id: "UUID", ledger_account_id: "UUID", amount: "INT8", currency: "STRING" }.freeze

    def initialize(db, shard: rand(SHARDS))
      Jwallet::Shared::Db.require_transaction!(db)
      @db = db
      @rules = {}
      @held = {}
      @changes = Hash.new(0)
      @journals = []
      @postings = []
      @shard = shard
    end

    # Locks the balances of those accounts that have a floor. Naming the others
    # too saves reading about each of them later.
    def hold(account_ids)
      ids = account_ids.uniq
      learn(ids)
      floored = ids.select { @rules[it]&.floor }
      rows = BULK.find(@db, BALANCES, floored, mode: :update, key: :ledger_account_id)
      # A missing row would skip the funds check, so it must never pass quietly.
      raise UnknownAccount, "no balance row for: #{(floored - rows.keys).join(', ')}" unless rows.size == floored.size

      rows.each { |id, row| @held[id] = row[:amount] }
    end

    # hold as a Bulk::Reading, for accounts nothing is known about yet. The
    # locks are the same and in the same order.
    def holding(account_ids)
      return BULK::Reading.of(nil) if account_ids.empty?

      sql = "SELECT b.ledger_account_id, b.amount, a.currency FROM #{BULK.rows_sql(@db, ['UUID'], account_ids.uniq.sort.zip)} " \
            "INNER LOOKUP JOIN ledger.ledger_accounts AS a ON a.id = v.c0 AND a.non_negative " \
            "INNER LOOKUP JOIN ledger.balances AS b ON b.ledger_account_id = v.c0 FOR UPDATE OF b"
      BULK::Reading.of(sql) do |rows|
        rules = rows.to_h { [it[:ledger_account_id], AccountRules::Rule.new(currency: it[:currency], floor: true)] }
        AccountRules.store(rules)
        @rules.update(rules)
        rows.each { @held[it[:ledger_account_id]] = it[:amount] }
      end
    end

    # Adds one journal. entries: [[ledger_account_id, signed_amount_minor], ...],
    # summing to zero. Raises, and adds nothing, when it cannot be. Returns its id.
    def post(kind:, reference_type:, reference_id:, currency:, entries:)
      entries = Book.normalise(entries)
      deltas = entries.each_with_object(Hash.new(0)) { |(account, amount), sum| sum[account] += amount }
      check_accounts!(deltas.keys, currency)
      check_funds!(deltas)

      id = Jwallet::Shared::Ids.fresh
      @journals << [id, kind, reference_type, reference_id]
      entries.each_with_index { |(account, amount), line| @postings << [Book.line_id(id, line), id, account, amount, currency] }
      deltas.each { |account, delta| @changes[account] += delta }
      id
    end

    # Writes the journals, their postings, every balance change and the
    # caller's own INSERTs and UPDATEs (SQL without RETURNING) in one statement.
    def write!(also: [])
      floored, sharded = @changes.reject { |_, delta| delta.zero? }.partition { |id, _| @rules.fetch(id).floor }
      BULK.run_together(@db, [BULK.insert_sql(@db, JOURNALS, JOURNAL, @journals),
                              BULK.insert_sql(@db, POSTINGS, POSTING, @postings),
                              *also, balances_sql(floored), shards_sql(sharded)])
    end

    # A posting's id is its journal's with the number of the line at the end. It
    # always stands beside the journal's, so on disk it takes next to nothing,
    # where a random one is a quarter of the ledger's size.
    def self.line_id(journal_id, line) = "#{journal_id[0, 32]}#{format('%04x', line)}"

    def self.normalise(entries)
      entries = entries.map { |account, amount| [account.to_s, Integer(amount)] }
      raise UnbalancedJournal, "a journal needs at least two postings" if entries.size < 2
      raise ArgumentError, "a journal has at most #{MOST_LINES} postings" if entries.size > MOST_LINES
      raise UnbalancedJournal, "a posting cannot be zero" if entries.any? { |_, amount| amount.zero? }
      raise UnbalancedJournal, "postings sum to #{entries.sum(&:last)}, not zero" unless entries.sum(&:last).zero?

      entries
    end

    private

    def learn(ids)
      unknown = ids - @rules.keys
      @rules.update(AccountRules.fetch(@db, unknown)) if unknown.any?
    end

    # They exist, hold the currency, and are locked if they have a floor.
    def check_accounts!(ids, currency)
      learn(ids)
      missing = ids.reject { @rules.key?(it) }
      raise UnknownAccount, "unknown ledger accounts: #{missing.join(', ')}" if missing.any?

      wrong = ids.reject { |id| @rules.fetch(id).currency == currency }
      raise CurrencyMismatch, "accounts #{wrong.join(', ')} are not in #{currency}" if wrong.any?

      loose = ids.select { @rules.fetch(it).floor && !@held.key?(it) }
      raise ArgumentError, "hold these accounts before posting to them: #{loose.join(', ')}" if loose.any?
    end

    def check_funds!(deltas)
      deltas.sort.each do |account, delta|
        next unless delta.negative? && @rules.fetch(account).floor
        raise InsufficientFunds, account if (@held.fetch(account) + @changes[account] + delta).negative?
      end
    end

    def balances_sql(changes)
      return if changes.empty?

      "UPDATE #{@db.literal(BALANCES)} AS b SET amount = b.amount + v.c1, version = b.version + 1, updated_at = now() " \
        "FROM #{BULK.rows_sql(@db, %w[UUID INT8], changes)} WHERE b.ledger_account_id = v.c0"
    end

    # Blind increments: the row's amount is never read here, only added to.
    def shards_sql(changes)
      return if changes.empty?

      rows = changes.map { |account, delta| [account, @shard, delta] }
      "#{BULK.insert_sql(@db, BALANCE_SHARDS, { ledger_account_id: 'UUID', shard: 'INT2', amount: 'INT8' }, rows)} " \
        "ON CONFLICT (ledger_account_id, shard) DO UPDATE " \
        "SET amount = balance_shards.amount + excluded.amount, updated_at = now()"
    end
  end
end
