# frozen_string_literal: true

require "securerandom"

# Buyer wallets. A wallet's money is the balance of its own ledger account,
# which may never go negative; this pack decides who may move it and why.
#
# Each public method here is a use case unless it says otherwise: it opens its
# own retrying transaction, so call it from a transport (gRPC, a workflow
# activity), not from inside another transaction.
module Wallet
  WALLETS = Sequel[:wallet][:wallets]
  TRANSFERS = Sequel[:wallet][:transfers]
  EVENTS_TOPIC = "jwallet.ledger.v1"

  class NotFound < StandardError; end
  class InvalidRequest < StandardError; end

  module_function

  # Returns the id of the owner's wallet in this currency, opening it first if
  # needed. Safe to call repeatedly and concurrently: the wallet row is claimed
  # with INSERT ... ON CONFLICT DO NOTHING on (owner_id, currency), and a
  # request that loses the claim rolls back its unused ledger account and
  # returns the winner's wallet.
  def open(db, owner_id:, currency:)
    validate_currency!(currency)
    raise InvalidRequest, "owner_id must be a UUID" unless Jwallet::Shared::Ids.uuid?(owner_id)

    existing = db[WALLETS].where(owner_id:, currency:).get(:id)
    return existing if existing

    created = Jwallet::Shared::Db.transaction(db) { create(db, owner_id:, currency:) || raise(Sequel::Rollback) }
    created || db[WALLETS].where(owner_id:, currency:).get(:id)
  end

  # Returns a Money for the wallet's available balance.
  def balance(db, wallet_id)
    raise NotFound, "wallet #{wallet_id} not found" unless Jwallet::Shared::Ids.uuid?(wallet_id)

    view(db, id: wallet_id)&.fetch(:available) or raise NotFound, "wallet #{wallet_id} not found"
  end

  # The owner's wallet in this currency, opened on first use, with what it
  # holds: {id:, available:}. One statement for a wallet that exists, which is
  # nearly always, because every buyer screen starts here.
  def open_with_balance(db, owner_id:, currency:)
    validate_currency!(currency)
    raise InvalidRequest, "owner_id must be a UUID" unless Jwallet::Shared::Ids.uuid?(owner_id)

    view(db, owner_id:, currency:) || view(db, id: Wallet.open(db, owner_id:, currency:))
  end

  def view(db, **which)
    row = db[WALLETS].join(Ledger::BALANCES, ledger_account_id: :ledger_account_id).where(which)
                     .select(:id, :currency, :amount).first
    row && { id: row[:id], available: Jwallet::Shared::Money.new(amount_minor: row[:amount], currency: row[:currency]) }
  end
  private_class_method :view

  # Moves money between two wallets once per idempotency key.
  # Returns {"transfer_id" => ..., "journal_id" => ...}.
  def transfer(db, actor:, key:, from_wallet_id:, to_wallet_id:, amount:)
    Transfer.new(db).call(actor:, key:, from_wallet_id:, to_wallet_id:, amount:)
  end

  # The same transfer for another pack's use case (paying a money request), in
  # that pack's transaction and under its idempotency key.
  def transfer_within(db, from_wallet_id:, to_wallet_id:, amount:, &)
    Jwallet::Shared::Db.require_transaction!(db)
    Transfer.new(db).within(from_wallet_id:, to_wallet_id:, amount:, &)
  end

  # Credits a wallet from the platform's test funding account, once per key.
  # Test money only: callers must gate this to sandbox use.
  # Returns {"journal_id" => ...}.
  def fund_for_test(db, actor:, key:, wallet_id:, amount:)
    TestFunding.new(db).call(actor:, key:, wallet_id:, amount:)
  end

  # What moved, newest first. Returns a History::Page. filter: kinds, words,
  # from and before, each optional (Search).
  def activity(db, wallet_id:, limit: History::DEFAULT_LIMIT, cursor: nil, **filter)
    History.list(db, wallet_id:, limit:, cursor:, **filter)
  end

  def find!(db, wallet_id)
    raise NotFound, "wallet #{wallet_id} not found" unless Jwallet::Shared::Ids.uuid?(wallet_id)

    db[WALLETS].where(id: wallet_id).first or raise NotFound, "wallet #{wallet_id} not found"
  end

  # For use inside a transaction that moves money out of or into wallets.
  # Takes a shared lock on each wallet row, in id order, and checks that each
  # is ACTIVE and holds the currency. A freeze or close needs an exclusive
  # lock, so it waits for in-flight payments instead of racing their checks.
  # Returns the wallet rows in the order given.
  def lock_for_movement!(db, wallet_ids, currency)
    Jwallet::Shared::Db.require_transaction!(db)
    wallet_ids.each { |id| raise NotFound, "wallet #{id} not found" unless Jwallet::Shared::Ids.uuid?(id) }
    rows = db[WALLETS].where(id: wallet_ids).order(:id).for_share.to_hash(:id)
    wallet_ids.map { |id| usable!(rows[id], id, currency) }
  end

  # Whose the wallets are and their ledger accounts, which never change:
  # {id => {owner_id:, ledger_account_id:}}. A Bulk::Reading.
  def owners(db, wallet_ids)
    asked = Jwallet::Shared::Bulk.rows_sql(db, ["UUID"], wallet_ids.uniq.zip)
    sql = "SELECT w.id, w.owner_id, w.ledger_account_id FROM #{asked} INNER LOOKUP JOIN wallet.wallets AS w ON w.id = v.c0"
    Jwallet::Shared::Bulk::Reading.of(sql) { |rows| rows.to_h { [it[:id], it] } }
  end

  # The same lock for a transaction that makes many payments: a Bulk::Reading
  # of {id => row} for those that exist. Ask usable! about each payment's.
  def lock_all(db, wallet_ids)
    Jwallet::Shared::Db.require_transaction!(db)
    Jwallet::Shared::Bulk.finding(db, WALLETS, wallet_ids, mode: :share)
  end

  # The locked row, if money in this currency may move in or out of it.
  def usable!(wallet, id, currency)
    raise NotFound, "wallet #{id} not found" unless wallet
    raise InvalidRequest, "wallet #{id} is #{wallet[:status]}" unless wallet[:status] == "ACTIVE"
    raise InvalidRequest, "wallet #{id} holds #{wallet[:currency]}, not #{currency}" unless wallet[:currency] == currency

    wallet
  end

  def validate_currency!(currency)
    raise InvalidRequest, "currency must be a 3-letter ISO code" unless currency.is_a?(String) && currency.match?(/\A[A-Z]{3}\z/)
  end

  # Returns the new wallet's id, or nil if the owner already has one.
  def create(db, owner_id:, currency:)
    wallet_id = Jwallet::Shared::Ids.lasting
    account_id = Ledger.open_account(db, owner_type: "wallet", owner_id: wallet_id, purpose: "available", currency:)
    claimed = db[WALLETS].insert_conflict(target: %i[owner_id currency]).returning(:id)
                         .insert(id: wallet_id, owner_id:, currency:, ledger_account_id: account_id)
    return nil if claimed.empty?

    Jwallet::Shared::Outbox.append(db, topic: EVENTS_TOPIC, partition_key: wallet_id, event_type: "wallet.opened",
                                       payload: { wallet_id:, owner_id:, currency: })
    wallet_id
  end
  private_class_method :create
end
