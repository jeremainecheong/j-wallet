# frozen_string_literal: true

module Accounts
  # API keys as a team manages them: role checks and history around
  # Merchants, which owns the keys. merchant_id picks test or live.
  module ApiKeys
    # How long the old key may keep working after a roll, in seconds.
    GRACE_PERIODS = [0, 3600, 86_400, 3 * 86_400, 7 * 86_400].freeze

    module_function

    def list(db, user_id:, organisation_id:, merchant_id:)
      authorized(db, user_id:, organisation_id:, merchant_id:) { Merchants.list_api_keys(db, merchant_id:) }
    end

    # Returns {"api_key_id", "secret"}; the secret is shown once.
    def create(db, user_id:, organisation_id:, merchant_id:, name:)
      name = Accounts.normalize_name(name, "key name")
      authorized(db, user_id:, organisation_id:, merchant_id:) do |mode|
        Billing.require_within_limit!(db, organisation_id, "api_keys", Merchants.api_key_count(db, merchant_id))
        key = Merchants.add_api_key!(db, merchant_id:, name:, created_by: user_id)
        Audit.record!(db, organisation_id:, user_id:, action: "api_key.created", target: name, detail: { mode: })
        key
      end
    end

    # Replaces a key. Returns the new key as create does, plus
    # "old_secret_sha256" so callers can drop a cached lookup of the old one.
    def roll(db, user_id:, organisation_id:, merchant_id:, api_key_id:, grace_seconds:)
      raise InvalidRequest, "choose one of the listed expiry times" unless GRACE_PERIODS.include?(grace_seconds)

      authorized(db, user_id:, organisation_id:, merchant_id:) do |mode|
        old, key = Merchants.roll_api_key!(db, merchant_id:, api_key_id:, grace_seconds:, created_by: user_id)
        Audit.record!(db, organisation_id:, user_id:, action: "api_key.rolled", target: old[:name],
                          detail: { mode:, grace_seconds: })
        key.merge("old_secret_sha256" => old[:secret_hash].unpack1("H*"))
      end
    end

    # Returns the revoked key's secret_sha256.
    def revoke(db, user_id:, organisation_id:, merchant_id:, api_key_id:)
      authorized(db, user_id:, organisation_id:, merchant_id:) do |mode|
        key = Merchants.revoke_api_key!(db, merchant_id:, api_key_id:)
        Audit.record!(db, organisation_id:, user_id:, action: "api_key.revoked", target: key[:name], detail: { mode: })
        key[:secret_hash].unpack1("H*")
      end
    end

    def authorized(db, user_id:, organisation_id:, merchant_id:)
      Jwallet::Shared::Db.transaction(db) do
        Access.require!(db, "developers.manage", user_id:, organisation_id:)
        mode = db[Merchants::TABLE].where(id: merchant_id, organisation_id:).get(:mode) if Jwallet::Shared::Ids.uuid?(merchant_id)
        raise NotFound, "merchant not found" unless mode

        yield mode.downcase
      end
    end
    private_class_method :authorized
  end
end
