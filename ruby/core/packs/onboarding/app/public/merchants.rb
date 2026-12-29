# frozen_string_literal: true

require "digest"
require "securerandom"

# Merchants: who can sell through J-Wallet and on what terms. Stripe Connect
# onboarding, verification and product eligibility are in Onboarding.
module Merchants
  TABLE = Sequel[:onboarding][:merchants]
  API_KEYS = Sequel[:onboarding][:api_keys]
  SECRET_PREFIX = "sk_test_"

  class NotFound < StandardError; end
  class InvalidRequest < StandardError; end
  # The secret is unknown or revoked, or its merchant is not ACTIVE.
  class Unauthenticated < StandardError; end

  module_function

  # Creates a merchant once per idempotency key. Returns {"merchant_id" => ...}.
  def create(db, actor:, key:, name:, fee_bps:)
    raise InvalidRequest, "name is required" if name.to_s.strip.empty?
    raise InvalidRequest, "fee_bps must be between 0 and 10000" unless fee_bps.is_a?(Integer) && fee_bps.between?(0, 10_000)

    Jwallet::Shared::Db.transaction(db) do
      Idempotency.run(db, actor:, operation: "merchants.create", key:, params: { name:, fee_bps: }) do
        merchant_id = SecureRandom.uuid
        db[TABLE].insert(id: merchant_id, name:, fee_bps:)
        { "merchant_id" => merchant_id }
      end
    end
  end

  def find!(db, merchant_id)
    raise NotFound, "merchant #{merchant_id} not found" unless Jwallet::Shared::Ids.uuid?(merchant_id)

    db[TABLE].where(id: merchant_id).first or raise NotFound, "merchant #{merchant_id} not found"
  end

  # For use inside a transaction that pays the merchant: takes a shared lock
  # on the merchant row so a suspension waits for in-flight payments, and
  # checks the merchant is ACTIVE. Returns the row.
  def lock_active!(db, merchant_id)
    Jwallet::Shared::Db.require_transaction!(db)
    merchant = db[TABLE].where(id: merchant_id).for_share.first or raise NotFound, "merchant #{merchant_id} not found"
    raise InvalidRequest, "merchant #{merchant_id} is #{merchant[:status]}" unless merchant[:status] == "ACTIVE"

    merchant
  end

  # Issues a secret API key. Returns {"api_key_id", "secret"}; the secret is
  # not stored and cannot be shown again.
  def create_api_key(db, merchant_id:)
    secret = "#{SECRET_PREFIX}#{SecureRandom.alphanumeric(43)}" # 43 base62 chars ~ 256 bits
    api_key_id = SecureRandom.uuid
    Jwallet::Shared::Db.transaction(db) do
      merchant = find!(db, merchant_id)
      db[API_KEYS].insert(id: api_key_id, merchant_id: merchant[:id], prefix: secret[0, SECRET_PREFIX.length + 4],
                          secret_hash: Sequel.blob(secret_hash(secret)))
      announce_api_key(db, merchant, api_key_id, secret[0, SECRET_PREFIX.length + 4])
    end
    { "api_key_id" => api_key_id, "secret" => secret }
  end

  # Returns {"merchant_id", "api_key_id"} for a live key of an ACTIVE merchant.
  def authenticate(db, secret:)
    raise Unauthenticated, "invalid API key" unless secret.is_a?(String) && secret.start_with?(SECRET_PREFIX)

    row = db[API_KEYS].join(TABLE, id: :merchant_id)
                      .where(secret_hash: Sequel.blob(secret_hash(secret)), revoked_at: nil, status: "ACTIVE")
                      .select(Sequel[:api_keys][:id], :merchant_id).first
    raise Unauthenticated, "invalid API key" unless row

    { "merchant_id" => row[:merchant_id], "api_key_id" => row[:id] }
  end

  # Revoking twice is a no-op.
  def revoke_api_key(db, merchant_id:, api_key_id:)
    unless Jwallet::Shared::Ids.uuid?(api_key_id) && Jwallet::Shared::Ids.uuid?(merchant_id)
      raise NotFound, "api key #{api_key_id} not found"
    end

    Jwallet::Shared::Db.transaction(db) do
      key = db[API_KEYS].where(id: api_key_id, merchant_id:).first or raise NotFound, "api key #{api_key_id} not found"
      db[API_KEYS].where(id: key[:id], revoked_at: nil).update(revoked_at: Sequel::CURRENT_TIMESTAMP)
    end
    nil
  end

  # Tells the people behind the shop, so a key they did not create stands out.
  def announce_api_key(db, merchant, api_key_id, prefix)
    Jwallet::Mailer::Contacts.merchant_emails(db, merchant[:id]).each do |email|
      Jwallet::Mailer.enqueue(db, template: "api_key_created", to: email, dedupe_key: "api_key_created/#{api_key_id}/#{email}",
                                  owner: "merchant:#{merchant[:id]}", data: { merchant: merchant[:name], prefix: })
    end
  end

  def secret_hash(secret) = Digest::SHA256.digest(secret)
  private_class_method :secret_hash, :announce_api_key

  # lock_active! plus the platform's accept_payments decision: the merchant
  # must have finished Stripe onboarding, with no restriction on payments.
  # For any code that is about to take money for the merchant. Raises
  # Onboarding::NotEligible with the reasons.
  def lock_payable!(db, merchant_id)
    merchant = lock_active!(db, merchant_id)
    Onboarding.require_eligible!(db, merchant_id, "accept_payments", merchant:)
    merchant
  end

  # Where and whether a merchant can be paid out. nil when the merchant has
  # no Stripe connected account yet. Gate payouts on "eligible", the
  # platform's decision, not on Stripe's payouts_enabled alone.
  def payout_destination(db, merchant_id)
    status = Onboarding.status(db, merchant_id)
    return nil unless status["stripe_account_id"]

    decision = status["eligibility"].fetch("receive_payouts")
    { stripe_account_id: status["stripe_account_id"], payouts_enabled: status["payouts_enabled"],
      eligible: decision["eligible"], reasons: decision["reasons"] }
  end
end
