# frozen_string_literal: true

module Onboarding
  # Remembers which bank account Stripe pays the merchant on and since when.
  # A different account is what a thief would set first, so the change is
  # dated (payouts pause for a day after it) and the owners are told.
  class PayoutAccount
    KINDS = %w[bank_account card].freeze

    # {"id", "kind", "name", "last4", "instant", "fingerprint"} or nil.
    def self.normalize(account)
      return nil unless account.is_a?(Hash) && account["id"] && KINDS.include?(account["kind"])

      { external_account_id: account["id"].to_s, kind: account["kind"], name: account["name"].to_s, last4: account["last4"].to_s,
        instant: account["instant"] == true, fingerprint: account["fingerprint"]&.to_s }
    end

    def initialize(db)
      @db = db
    end

    # connected: the onboarding.connected_accounts row, locked by the caller.
    def apply(connected, found, observed_at)
      merchant_id = connected[:merchant_id]
      known = @db[PAYOUT_ACCOUNTS].where(merchant_id:).first
      return @db[PAYOUT_ACCOUNTS].insert(merchant_id:, since: connected[:created_at], **found) unless known

      changed = !same?(known, found)
      dates = changed ? { since: observed_at, changed_at: observed_at } : {}
      @db[PAYOUT_ACCOUNTS].where(merchant_id:).update(**found, **dates, updated_at: Sequel::CURRENT_TIMESTAMP)
      announce(merchant_id, found, observed_at) if changed
    end

    private

    # Taking the same account off and adding it again gives it a new id but
    # not a new fingerprint.
    def same?(known, found)
      return known[:fingerprint] == found[:fingerprint] if known[:fingerprint] && found[:fingerprint]

      known[:external_account_id] == found[:external_account_id]
    end

    def announce(merchant_id, found, changed_at)
      Onboarding.emit(@db, merchant_id, "merchant.payout_account_updated",
                      bank_name: found[:name], last4: found[:last4], changed_at: changed_at.utc.iso8601)
    end
  end
end
