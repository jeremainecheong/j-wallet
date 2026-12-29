# frozen_string_literal: true

require "securerandom"
require "time"

module Onboarding
  # Sandbox shortcut for tests and load generation: gives a merchant a sample
  # application and a synthetic, fully verified connected account without
  # calling Stripe. The account id does not exist at Stripe, so payouts to it
  # fail; demos that pay out use the real MerchantOnboarding workflow
  # against the Stripe fake instead. Transports must gate this to sandbox use.
  class TestVerification
    OPERATION = "onboarding.verify_for_test"

    def initialize(db)
      @db = db
    end

    def call(actor:, key:, merchant_id:)
      Merchants.find!(@db, merchant_id)
      account_id = "acct_test_#{merchant_id.delete('-')[0, 16]}"
      submit(actor:, key:, merchant_id:)
      Onboarding.record_connected_account(@db, merchant_id:, stripe_account_id: account_id)
      Onboarding.apply_account(@db, snapshot: verified(account_id), observed_at: Time.now.utc.iso8601(6))
    end

    private

    def submit(actor:, key:, merchant_id:)
      return if @db[LEGAL_ENTITIES].where(merchant_id:).any?

      person = { first_name: "Test", last_name: "Representative", email: "rep@merchant.test" }
      Onboarding.submit_application(
        @db, actor:, key: "#{OPERATION}:#{key}",
             application: { merchant_id:, business_type: "company", legal_name: "Test Merchant", country: "US",
                            support_email: "support@merchant.test", representative: person, capabilities: ["card_payments"] }
      )
    rescue AlreadySubmitted
      nil
    end

    def verified(account_id)
      {
        "id" => account_id, "charges_enabled" => true, "payouts_enabled" => true, "details_submitted" => true,
        "payout_account" => { "id" => "ba_test_#{account_id.delete_prefix('acct_test_')}", "kind" => "bank_account",
                              "name" => "Test Bank", "last4" => "6789", "instant" => true },
        "capabilities" => { "card_payments" => "active", "transfers" => "active" },
        "requirements" => { "currently_due" => [], "eventually_due" => [], "past_due" => [], "pending_verification" => [],
                            "disabled_reason" => nil, "current_deadline" => nil }
      }
    end
  end
end
