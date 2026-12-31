# frozen_string_literal: true

require "securerandom"

module Accounts
  module Organisations
    DEFAULT_FEE_BPS = 290
    MAX_OWNED = 10

    module_function

    # Creates an organisation with its test and live merchants, owned by the
    # user, once per key. The test merchant can create orders straight away.
    def create(db, user_id:, key:, name:)
      name = Accounts.normalize_name(name, "business name")
      created = Jwallet::Shared::Db.transaction(db) do
        Idempotency.run(db, actor: "user:#{user_id}", operation: "organisations.create", key:, params: { name: }) do
          db[USERS].where(id: user_id).for_update.first or raise NotFound, "user not found"
          if db[MEMBERSHIPS].where(user_id:, role: "OWNER").count >= MAX_OWNED
            raise Conflict, "you already own #{MAX_OWNED} businesses"
          end

          id = SecureRandom.uuid
          db[ORGANISATIONS].insert(id:, name:, created_by: user_id)
          db[MEMBERSHIPS].insert(organisation_id: id, user_id:, role: "OWNER")
          Merchants::MODES.each { |mode| Merchants.add!(db, organisation_id: id, mode:, name:, fee_bps: DEFAULT_FEE_BPS) }
          Billing.enrol!(db, organisation_id: id)
          Audit.record!(db, organisation_id: id, user_id:, action: "organisation.created", detail: { name: })
          { "organisation_id" => id }
        end
      end
      find!(db, user_id:, organisation_id: created.fetch("organisation_id"))
    end

    # The name is also what buyers see at checkout.
    def rename(db, user_id:, organisation_id:, name:)
      name = Accounts.normalize_name(name, "business name")
      Jwallet::Shared::Db.transaction(db) do
        Access.require!(db, "organisation.rename", user_id:, organisation_id:)
        db[ORGANISATIONS].where(id: organisation_id).update(name:)
        db[Merchants::TABLE].where(organisation_id:).update(name:)
        Audit.record!(db, organisation_id:, user_id:, action: "organisation.renamed", detail: { name: })
      end
      find!(db, user_id:, organisation_id:)
    end

    def find!(db, user_id:, organisation_id:)
      for_user(db, user_id:).find { it["id"] == organisation_id } or raise NotFound, "organisation not found"
    end

    # The user's organisations, oldest membership first.
    def for_user(db, user_id:)
      rows = db[MEMBERSHIPS].join(ORGANISATIONS, id: :organisation_id).where(user_id:)
                            .order(Sequel[:memberships][:created_at], :organisation_id)
                            .select(:organisation_id, :role, :location_ids, :name).all
      merchants = db[Merchants::TABLE].where(organisation_id: rows.map { it[:organisation_id] })
                                      .select(:id, :organisation_id, :mode).all.group_by { it[:organisation_id] }
      rows.map do |row|
        ids = merchants.fetch(row[:organisation_id], []).to_h { [it[:mode], it[:id]] }
        { "id" => row[:organisation_id], "name" => row[:name], "role" => row[:role],
          "permissions" => Roles.permissions(row[:role]), "location_ids" => Reach.load(row[:location_ids]),
          "test_merchant_id" => ids["TEST"], "live_merchant_id" => ids["LIVE"], "live_open" => Merchants.live_mode? }
      end
    end
  end
end
