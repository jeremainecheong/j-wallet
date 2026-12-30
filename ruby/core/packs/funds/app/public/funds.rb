# frozen_string_literal: true

require "time"

# Merchant money. A merchant's balance in a currency is held in four ledger
# accounts, all owned by this pack:
#
#   pending    payments land here; not yet released to the merchant
#   available  released; payouts draw from it. Never negative
#   held       kept back by a hold (risk review, a dispute). Never negative
#   reserve    kept back against future exposure (rolling reserve)
#
# A hold or reserve is not a fee or a debit: it moves money between the
# merchant's own accounts, so the merchant's total position is unchanged
# while the available balance goes down. Every move is a ledger journal, and
# funds.holds / funds.releases record why it happened.
#
# Methods ending in ! run inside the caller's Db.transaction (for other packs
# that hold or release funds as part of their own work). The others are use
# cases that open their own retrying transaction.
module Funds
  HOLDS = Sequel[:funds][:holds]
  RELEASES = Sequel[:funds][:releases]
  RELEASE_ITEMS = Sequel[:funds][:release_items]
  RESERVE_POLICIES = Sequel[:funds][:reserve_policies]
  # Merchant-visible events go to the payments topic with a merchant_id.
  EVENTS_TOPIC = "jwallet.payments.v1"
  BUCKETS = %i[pending available held reserve].freeze
  KINDS = %w[HOLD RESERVE].freeze

  class NotFound < StandardError; end
  class InvalidRequest < StandardError; end
  # The hold has already ended in a different way (released vs consumed).
  class InvalidState < StandardError; end

  module_function

  # The merchant's ledger account for a bucket (:pending, :available, :held,
  # :reserve) in a currency, opened on first use. Pending may go negative
  # (refunds and disputes after release); the others may not, so the ledger's
  # funds check stops a payout or hold from spending money twice. Must run
  # inside Db.transaction.
  def merchant_account(db, merchant_id, bucket, currency)
    raise ArgumentError, "unknown bucket #{bucket}" unless BUCKETS.include?(bucket)

    Ledger.account_for(db, owner_type: "merchant", owner_id: merchant_id, purpose: bucket.to_s, currency:,
                           non_negative: bucket != :pending)
  end

  # The same for many shops at once: a Bulk::Reading of {[merchant_id, currency] => account id}.
  def merchant_pending_accounts(db, merchants)
    Ledger.accounts_for(db, merchants, owner_type: "merchant", purpose: "pending", non_negative: false)
  end

  def merchant_pending_account(db, merchant_id, currency) = merchant_account(db, merchant_id, :pending, currency)

  # The account id, or nil if it was never opened. Works outside a transaction.
  def merchant_account_id(db, merchant_id, bucket, currency)
    db[Ledger::ACCOUNTS].where(owner_type: "merchant", owner_id: merchant_id, purpose: bucket.to_s, currency:).get(:id)
  end

  def bucket_balance(db, merchant_id, bucket, currency)
    account = merchant_account_id(db, merchant_id, bucket, currency)
    account ? Ledger.balance(db, account) : 0
  end

  def merchant_pending_balance(db, merchant_id, currency) = bucket_balance(db, merchant_id, :pending, currency)

  # What the merchant may be paid now, in minor units.
  def available_balance(db, merchant_id, currency) = bucket_balance(db, merchant_id, :available, currency)

  # Every bucket in minor units, plus the total position, in one statement and
  # so from one snapshot.
  # Returns {pending:, available:, held:, reserved:, total:}.
  def balances(db, merchant_id, currency)
    accounts = db[Ledger::ACCOUNTS].where(owner_type: "merchant", owner_id: merchant_id, currency:)
                                   .select_hash(:purpose, :id)
    held = Ledger.balances(db, accounts.values)
    amounts = BUCKETS.to_h { |bucket| [bucket, held.fetch(accounts[bucket.to_s], 0)] }
    { pending: amounts[:pending], available: amounts[:available], held: amounts[:held], reserved: amounts[:reserve],
      total: amounts.values.sum }
  end

  # The rolling reserve kept from a release, rounded down in minor units.
  def reserve_for(amount_minor, reserve_bps) = amount_minor * reserve_bps / 10_000

  # --- Inside the caller's transaction -------------------------------------

  # Makes amount_minor unavailable: takes it from available first and the rest
  # from pending, so it never fails for lack of funds (pending may go
  # negative). uncleared: the money is that of a payment made just now, so it
  # comes from pending, and what the merchant earned earlier stays theirs to
  # pay out. Idempotent per (reference_type, reference_id, kind): a second
  # call returns the existing hold. Returns {"hold_id", "journal_id"}.
  def hold!(db, merchant_id:, currency:, amount_minor:, reason:, kind: "HOLD", reference_type: nil, reference_id: nil,
            release_after: nil, uncleared: false)
    Holds.new(db).place(merchant_id:, currency:, amount_minor:, reason:, kind:, reference_type:, reference_id:,
                        release_after:, uncleared:)
  end

  # Gives a hold's money back to where it came from. Returns the journal id;
  # a second call returns the same one.
  def release_hold!(db, hold_id:) = Holds.new(db).release(hold_id:)

  # Sends a hold's money to another ledger account (a lost dispute) under the
  # given journal kind. Returns the journal id; a second call returns the same.
  def consume_hold!(db, hold_id:, to_ledger_account_id:, kind:)
    Holds.new(db).consume(hold_id:, to_ledger_account_id:, kind:)
  end

  # --- Use cases (own transaction) -----------------------------------------

  # Places a hold or a fixed reserve once per idempotency key.
  # Returns {"hold_id", "journal_id"}.
  def place_hold(db, actor:, key:, merchant_id:, amount:, reason:, kind: "HOLD", release_after: nil)
    params = { merchant_id:, amount_minor: amount.amount_minor, currency: amount.currency, reason:, kind:,
               release_after: release_after&.utc&.iso8601 }
    Jwallet::Shared::Db.transaction(db) do
      Idempotency.run(db, actor:, operation: "funds.place_hold", key:, params:) do
        hold!(db, merchant_id:, currency: amount.currency, amount_minor: amount.amount_minor, reason:, kind:,
                  release_after:)
      end
    end
  end

  # Releases a hold once per idempotency key. Returns {"hold_id", "journal_id"}.
  def release_hold(db, actor:, key:, hold_id:)
    Jwallet::Shared::Db.transaction(db) do
      Idempotency.run(db, actor:, operation: "funds.release_hold", key:, params: { hold_id: }) do
        { "hold_id" => hold_id, "journal_id" => release_hold!(db, hold_id:) }
      end
    end
  end

  # Sets the merchant's rolling reserve: reserve_bps of each release is kept
  # for reserve_days. Zero bps turns it off. Returns the policy.
  def set_reserve_policy(db, actor:, key:, merchant_id:, reserve_bps:, reserve_days:)
    check_range!("reserve_bps", reserve_bps, 0..10_000)
    check_range!("reserve_days", reserve_days, 0..365)

    Jwallet::Shared::Db.transaction(db) do
      Idempotency.run(db, actor:, operation: "funds.set_reserve_policy", key:,
                          params: { merchant_id:, reserve_bps:, reserve_days: }) do
        merchant_id = find_merchant!(db, merchant_id)
        db[RESERVE_POLICIES].insert_conflict(target: :merchant_id,
                                             update: { reserve_bps:, reserve_days:, updated_at: Sequel::CURRENT_TIMESTAMP })
                            .insert(merchant_id:, reserve_bps:, reserve_days:)
        { "merchant_id" => merchant_id, "reserve_bps" => reserve_bps, "reserve_days" => reserve_days }
      end
    end
  end

  # Releases the merchant's pending postings made at or before as_of to
  # available, keeping the rolling reserve. Naturally idempotent: each posting
  # is released once. Returns {"release_id", "journal_id", "amount_minor",
  # "reserved_minor", "hold_id"} or nil when nothing positive is due.
  def release_pending(db, merchant_id:, currency:, as_of: Time.now)
    Jwallet::Shared::Db.transaction(db) { Release.new(db).call(merchant_id:, currency:, as_of:) }
  end

  # Releases pending funds made at or before as_of for every merchant that
  # still holds some, each merchant in its own transaction (see
  # release_pending). Run on a schedule. With thousands of shops that takes minutes, so it stops when `stop_at`
  # (Funds.clock) has passed, and goes on `after` the merchant it got to. Returns {"merchants", "amount_minor",
  # "reserved_minor"} for what was released, "last" for the merchant it got to, and "more" when it stopped early.
  def release_all_pending(db, currency:, as_of: Time.now, after: nil, stop_at: nil)
    waiting = merchants_with_unreleased(db, currency, after:)
    seen = 0
    released = waiting.lazy.take_while { stop_at.nil? || seen.zero? || clock < stop_at }.filter_map do |merchant_id|
      seen += 1
      release_pending(db, merchant_id:, currency:, as_of:)
    rescue Merchants::Elsewhere
      nil # it left for another cluster a moment ago
    end.to_a
    { "merchants" => released.size, "amount_minor" => released.sum { |r| r["amount_minor"] },
      "reserved_minor" => released.sum { |r| r["reserved_minor"] },
      "last" => seen.zero? ? after : waiting[seen - 1], "more" => seen < waiting.size }
  end

  def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)

  # Shops that may have something to release. Unreleased postings add up to
  # exactly what the pending account holds (a release claims its own debit
  # too), so an account that is not above zero has nothing to give, and nobody has to
  # read the history of every shop to find that out. Joined before the union, or the balance of every customer is
  # read too.
  def merchants_with_unreleased(db, currency, after: nil)
    pending = db[Ledger::ACCOUNTS].where(owner_type: "merchant", purpose: "pending", currency:)
    pending = pending.where { owner_id > after } if after
    pending = pending.exclude(owner_id: Merchants.elsewhere(db))
    held = %i[balances balance_shards].map do |table|
      pending.join(Sequel[:ledger][table], ledger_account_id: :id).select(:owner_id, :amount)
    end
    held.reduce { |all, part| all.union(part, all: true) }
        .group(:owner_id).having { sum(:amount) > 0 } # rubocop:disable Style/NumericPredicate
        .order(:owner_id).select_map(:owner_id)
  end

  # Releases every active hold or reserve whose release_after has passed, each
  # in its own transaction. Returns how many were released: `limit` at most, or with `stop_at` (Funds.clock) as many as
  # there are until then.
  def release_due(db, now: Time.now, limit: 500, stop_at: nil)
    released = release_some(db, now, limit)
    return released if stop_at.nil? || released < limit || clock >= stop_at

    released + release_due(db, now:, limit:, stop_at:)
  end

  def release_some(db, now, limit)
    due = db[HOLDS].where(status: "ACTIVE").where { release_after <= now }.order(:release_after).limit(limit).select_map(:id)
    due.count do |hold_id|
      Jwallet::Shared::Db.transaction(db) { Holds.new(db).release(hold_id:, only_if_active: true) }
    end
  end

  def find_hold!(db, hold_id)
    raise NotFound, "hold #{hold_id} not found" unless Jwallet::Shared::Ids.uuid?(hold_id)

    db[HOLDS].where(id: hold_id).first or raise NotFound, "hold #{hold_id} not found"
  end

  # The merchant's holds and reserves, newest first, as Hashes with string keys.
  def holds(db, merchant_id:, currency: nil, status: nil, limit: 100)
    scope = db[HOLDS].where(merchant_id:)
    scope = scope.where(currency:) if currency
    scope = scope.where(status:) if status
    scope.reverse(:created_at).limit(limit).all.map { |row| hold_to_h(row) }
  end

  def hold_to_h(row)
    {
      "id" => row[:id], "merchant_id" => row[:merchant_id], "kind" => row[:kind], "amount_minor" => row[:amount],
      "currency" => row[:currency], "reason" => row[:reason], "status" => row[:status],
      "reference_type" => row[:reference_type], "reference_id" => row[:reference_id],
      "release_after" => row[:release_after], "created_at" => row[:created_at], "ended_at" => row[:ended_at]
    }
  end

  def check_range!(name, value, range)
    return if value.is_a?(Integer) && range.cover?(value)

    raise InvalidRequest, "#{name} must be between #{range.min} and #{range.max}"
  end

  def find_merchant!(db, merchant_id)
    Merchants.find!(db, merchant_id)[:id]
  rescue Merchants::NotFound => e
    raise NotFound, e.message
  end
end
