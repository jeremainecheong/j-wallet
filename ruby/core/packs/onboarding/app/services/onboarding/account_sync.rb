# frozen_string_literal: true

require "json"

module Onboarding
  # Applies a normalized Stripe account snapshot to the merchant's connected
  # account row. Snapshot keys (strings): id, charges_enabled, payouts_enabled,
  # details_submitted, capabilities {name => status}, requirements
  # {currently_due, eventually_due, past_due, pending_verification,
  # disabled_reason, current_deadline}, and payout_account (see PayoutAccount)
  # once the merchant has given one.
  class AccountSync
    REQUIREMENT_LISTS = %w[currently_due eventually_due past_due pending_verification].freeze

    def initialize(db)
      @db = db
    end

    def call(snapshot:, observed_at:)
      snapshot = normalize(snapshot)
      merchant_id = Jwallet::Shared::Db.transaction(@db) do
        account = @db[ACCOUNTS].where(stripe_account_id: snapshot["id"]).for_update.first
        raise InvalidRequest, "no merchant has Stripe account #{snapshot['id']}" unless account

        apply(account, snapshot, observed_at) unless account[:observed_at] && account[:observed_at] >= observed_at
        account[:merchant_id]
      end
      Onboarding.status(@db, merchant_id)
    end

    private

    def apply(account, snapshot, observed_at)
      merchant_id = account[:merchant_id]
      before = decision(merchant_id, account)
      status = Verification.status(snapshot, Onboarding.requested_capabilities(@db, merchant_id))
      @db[ACCOUNTS].where(merchant_id:).update(
        charges_enabled: snapshot["charges_enabled"], payouts_enabled: snapshot["payouts_enabled"],
        details_submitted: snapshot["details_submitted"], verification_status: status, observed_at:,
        capabilities: jsonb(snapshot["capabilities"]), requirements: jsonb(snapshot["requirements"]),
        updated_at: Sequel::CURRENT_TIMESTAMP
      )
      PayoutAccount.new(@db).apply(account, snapshot["payout_account"], observed_at) if snapshot["payout_account"]
      after = decision(merchant_id, @db[ACCOUNTS].where(merchant_id:).first)
      return if status == account[:verification_status] && after == before

      Onboarding.emit(@db, merchant_id, "merchant.verification_updated",
                      stripe_account_id: snapshot["id"], verification_status: status,
                      previous_status: account[:verification_status], eligibility: after,
                      next_actions: Verification.next_actions(snapshot))
    end

    def decision(merchant_id, account)
      Eligibility.decide(merchant: Merchants.find!(@db, merchant_id), account:,
                         restrictions: Onboarding.active_restrictions(@db, merchant_id))
    end

    def normalize(snapshot)
      raise InvalidRequest, "snapshot must be an object" unless snapshot.is_a?(Hash)

      s = JSON.parse(JSON.generate(snapshot))
      raise InvalidRequest, "snapshot id must be a Stripe account id" unless s["id"].to_s.start_with?("acct_")

      requirements = s["requirements"] || {}
      {
        "id" => s["id"],
        "charges_enabled" => s["charges_enabled"] == true,
        "payouts_enabled" => s["payouts_enabled"] == true,
        "details_submitted" => s["details_submitted"] == true,
        "payout_account" => PayoutAccount.normalize(s["payout_account"]),
        "capabilities" => (s["capabilities"] || {}).transform_values(&:to_s),
        "requirements" => REQUIREMENT_LISTS.to_h { |k| [k, Array(requirements[k]).map(&:to_s)] }
                                           .merge("disabled_reason" => requirements["disabled_reason"],
                                                  "current_deadline" => requirements["current_deadline"])
      }
    end

    def jsonb(value) = Sequel.cast(JSON.generate(value), :jsonb)
  end
end
