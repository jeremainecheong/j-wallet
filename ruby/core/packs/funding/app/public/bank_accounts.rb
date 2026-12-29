# frozen_string_literal: true

require "securerandom"

# Bank accounts a buyer linked for top-ups. Stripe holds the account number;
# J-Wallet keeps the PaymentMethod id, what to show, and Stripe's fingerprint,
# which is the same for everyone who links the account.
#
# Linking runs in the LinkBank workflow (orchestrator), like saving a card.
module BankAccounts
  TABLE = Sequel[:identity][:bank_accounts]
  MAX_ACCOUNTS = 3
  # Families share accounts; a dozen strangers do not.
  MAX_BUYERS_PER_ACCOUNT = 3
  TYPES = %w[checking savings].freeze

  class InvalidRequest < StandardError; end
  class NotFound < StandardError; end
  # The account may not be used here. The message is meant for the buyer.
  class Refused < StandardError; end

  module_function

  # Records an account Stripe confirmed for the buyer, who has agreed to be
  # debited. Linking the same account again returns the one already there.
  def record(db, buyer_id:, stripe_payment_method_id:, bank_name:, last4:, account_type:, fingerprint:)
    validate!(stripe_payment_method_id, bank_name, last4, account_type, fingerprint)
    Jwallet::Shared::Db.transaction(db) do
      owner = BuyerAccounts.lock!(db, buyer_id)
      existing = db[TABLE].where(stripe_payment_method_id:).first
      raise NotFound, "bank account not found" if existing && existing[:buyer_id] != buyer_id

      existing ||= active(db, buyer_id).where(fingerprint:).first
      next to_h(existing) if existing && existing[:status] == "ACTIVE"

      check_allowed!(db, buyer_id, fingerprint)
      id = SecureRandom.uuid
      db[TABLE].insert(id:, buyer_id:, stripe_payment_method_id:, bank_name:, last4:, account_type:, fingerprint:)
      BuyerAccounts.notify(db, owner, "bank_account_added", id, bank_name:, last4:)
      to_h(db[TABLE].where(id:).first)
    end
  end

  def list(db, buyer_id:)
    return [] unless Jwallet::Shared::Ids.uuid?(buyer_id)

    active(db, buyer_id).order(Sequel.desc(:created_at)).all.map { |row| to_h(row) }
  end

  # The buyer's own account, still linked. Raises NotFound for anybody else's.
  def find!(db, buyer_id:, id:)
    row = active(db, buyer_id).where(id:).first if Jwallet::Shared::Ids.uuid?(id) && Jwallet::Shared::Ids.uuid?(buyer_id)
    row or raise NotFound, "bank account not found"
  end

  # Unlinks the account (the caller detaches it in Stripe) and stops automatic
  # top-ups from it. Money already on its way still arrives.
  def remove(db, buyer_id:, id:)
    Jwallet::Shared::Db.transaction(db) do
      owner = BuyerAccounts.lock!(db, buyer_id)
      row = find!(db, buyer_id:, id:)
      db[TABLE].where(id:).update(removed_at: Sequel::CURRENT_TIMESTAMP)
      AutoTopups.stop_for_account(db, id)
      BuyerAccounts.notify(db, owner, "bank_account_removed", id, bank_name: row[:bank_name], last4: row[:last4])
      to_h(row)
    end
  end

  # The bank said never to debit this account again.
  def block(db, id, reason)
    Jwallet::Shared::Db.require_transaction!(db)
    db[TABLE].where(id:).update(status: "BLOCKED", blocked_reason: reason)
  end

  def to_h(row)
    { "id" => row[:id], "stripe_payment_method_id" => row[:stripe_payment_method_id], "bank_name" => row[:bank_name],
      "last4" => row[:last4], "account_type" => row[:account_type], "status" => row[:status],
      "blocked_reason" => row[:blocked_reason], "created_at" => row[:created_at] }
  end

  def active(db, buyer_id) = db[TABLE].where(buyer_id:, removed_at: nil)

  def check_allowed!(db, buyer_id, fingerprint)
    if active(db, buyer_id).count >= MAX_ACCOUNTS
      raise Refused, "You can link up to #{MAX_ACCOUNTS} bank accounts. Remove one to add another."
    end

    known = db[TABLE].where(fingerprint:)
    raise Refused, "This bank account cannot be used for top-ups. Link a different one." if known.where(status: "BLOCKED").any?

    others = known.where(removed_at: nil).exclude(buyer_id:).distinct.count(:buyer_id)
    return if others < MAX_BUYERS_PER_ACCOUNT && !BankTopups.owed_from?(db, fingerprint)

    raise Refused, "This bank account is already linked to other wallets. Link a different one."
  end

  def validate!(stripe_payment_method_id, bank_name, last4, account_type, fingerprint)
    raise InvalidRequest, "stripe_payment_method_id must start with pm_" unless stripe_payment_method_id.to_s.start_with?("pm_")
    raise InvalidRequest, "bank_name is required" if bank_name.to_s.empty?
    raise InvalidRequest, "last4 must be four digits" unless last4.to_s.match?(/\A\d{4}\z/)
    raise InvalidRequest, "account_type must be checking or savings" unless TYPES.include?(account_type)
    raise InvalidRequest, "fingerprint is required" if fingerprint.to_s.empty?
  end
  private_class_method :active, :check_allowed!, :validate!
end
