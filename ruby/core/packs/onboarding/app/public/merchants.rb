# frozen_string_literal: true

require "securerandom"

# Merchants: who can sell through J-Wallet and on what terms. Stripe Connect
# onboarding, verification and product eligibility are in Onboarding.
module Merchants
  TABLE = Sequel[:onboarding][:merchants]

  class NotFound < StandardError; end
  class InvalidRequest < StandardError; end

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
