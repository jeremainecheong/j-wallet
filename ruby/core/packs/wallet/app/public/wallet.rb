# frozen_string_literal: true

require "securerandom"

# Buyer wallets. A wallet's money is the balance of its own ledger account,
# which may never go negative; this pack decides who may move it and why.
#
# Each public method here is a use case: it opens its own retrying
# transaction, so call it from a transport (gRPC, a workflow activity), not
# from inside another transaction.
module Wallet
  WALLETS = Sequel[:wallet][:wallets]
  TRANSFERS = Sequel[:wallet][:transfers]
  EVENTS_TOPIC = "jwallet.ledger.v1"

  class NotFound < StandardError; end
  class InvalidRequest < StandardError; end

  module_function

  # Returns the id of the owner's wallet in this currency, opening it first if
  # needed. Safe to call repeatedly and concurrently.
  def open(db, owner_id:, currency:)
    validate_currency!(currency)
    Jwallet::Shared::Db.transaction(db) do
      db[WALLETS].where(owner_id:, currency:).get(:id) || create(db, owner_id:, currency:)
    end
  rescue Sequel::UniqueConstraintViolation
    # Another request opened it between our read and our insert.
    db[WALLETS].where(owner_id:, currency:).get(:id)
  end

  # Returns a Money for the wallet's available balance.
  def balance(db, wallet_id)
    wallet = find!(db, wallet_id)
    Jwallet::Shared::Money.new(amount_minor: Ledger.balance(db, wallet[:ledger_account_id]), currency: wallet[:currency])
  end

  # Moves money between two wallets once per idempotency key.
  # Returns {"transfer_id" => ..., "journal_id" => ...}.
  def transfer(db, actor:, key:, from_wallet_id:, to_wallet_id:, amount:)
    Transfer.new(db).call(actor:, key:, from_wallet_id:, to_wallet_id:, amount:)
  end

  # Credits a wallet from the platform's test funding account, once per key.
  # Test money only: callers must gate this to sandbox use.
  # Returns {"journal_id" => ...}.
  def fund_for_test(db, actor:, key:, wallet_id:, amount:)
    TestFunding.new(db).call(actor:, key:, wallet_id:, amount:)
  end

  def find!(db, wallet_id)
    raise NotFound, "wallet #{wallet_id} not found" unless uuid?(wallet_id)

    db[WALLETS].where(id: wallet_id).first or raise NotFound, "wallet #{wallet_id} not found"
  end

  def uuid?(value)
    value.is_a?(String) && value.match?(/\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/)
  end

  def validate_currency!(currency)
    raise InvalidRequest, "currency must be a 3-letter ISO code" unless currency.is_a?(String) && currency.match?(/\A[A-Z]{3}\z/)
  end

  def create(db, owner_id:, currency:)
    raise InvalidRequest, "owner_id must be a UUID" unless uuid?(owner_id)

    wallet_id = SecureRandom.uuid
    account_id = Ledger.open_account(db, owner_type: "wallet", owner_id: wallet_id, purpose: "available", currency:)
    db[WALLETS].insert(id: wallet_id, owner_id:, currency:, ledger_account_id: account_id)
    Jwallet::Shared::Outbox.append(db, topic: EVENTS_TOPIC, partition_key: wallet_id, event_type: "wallet.opened",
                                       payload: { wallet_id:, owner_id:, currency: })
    wallet_id
  end
  private_class_method :create
end
