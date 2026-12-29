# frozen_string_literal: true

module Accounts
  # Membership changes lock the organisation row, so two owners who demote or
  # remove each other at the same moment cannot leave it with none.
  module Members
    module_function

    def list(db, user_id:, organisation_id:)
      Jwallet::Shared::Db.transaction(db) do
        Access.require!(db, "business.view", user_id:, organisation_id:)
        db[MEMBERSHIPS].join(USERS, id: :user_id).where(organisation_id:)
                       .order(Sequel[:memberships][:created_at], :user_id)
                       .select(:user_id, :email, :name, :role, :location_ids, Sequel[:memberships][:created_at],
                               :last_sign_in_at).all
                       .map { it.merge(location_ids: Reach.load(it[:location_ids])).transform_keys(&:to_s) }
      end
    end

    # {email:, name:} of someone on the team of a merchant's organisation whose
    # role has the permission, or nil. For what is sent to them later.
    def reader(db, merchant_id:, user_id:, permission:)
      return unless [merchant_id, user_id].all? { Jwallet::Shared::Ids.uuid?(it) }

      organisation_id = db[Merchants::TABLE].where(id: merchant_id).get(:organisation_id)
      row = db[MEMBERSHIPS].join(USERS, id: :user_id).where(organisation_id:, user_id:).select(:email, :name, :role).first
      row.slice(:email, :name) if row && Roles.permissions(row[:role]).include?(permission)
    end

    # Places on the team in use: members, and people invited but not yet in.
    def places_taken(db, organisation_id:)
      invited = db[INVITES].where(organisation_id:, accepted_at: nil, revoked_at: nil).where(Sequel.lit("expires_at > now()"))
      db[MEMBERSHIPS].where(organisation_id:).count + invited.count
    end

    # Adds a member without an invite: for accepting one, and for seeding.
    # An existing member keeps their role. location_ids as in Reach. Runs in the caller's transaction.
    def add!(db, organisation_id:, user_id:, role:, location_ids: nil)
      Jwallet::Shared::Db.require_transaction!(db)
      db[MEMBERSHIPS].insert_conflict.insert(organisation_id:, user_id:, role: Roles.validate!(role),
                                             location_ids: Reach.dump(location_ids))
    end

    # location_ids: where a manager or cashier may be, nil for everywhere.
    def change_role(db, user_id:, organisation_id:, member_id:, role:, location_ids: nil)
      Roles.validate!(role)
      change(db, user_id:, organisation_id:, member_id:) do |actor_role, member|
        raise NotAllowed, "only an owner can make someone an owner" unless Roles.may_assign?(actor_role, role)

        location_ids = Reach.check!(db, organisation_id, role, location_ids)
        same = member[:role] == role
        next if same && location_ids == Reach.load(member[:location_ids])

        keep_an_owner!(db, organisation_id, member) unless role == "OWNER"
        db[MEMBERSHIPS].where(organisation_id:, user_id: member_id).update(role:, location_ids: Reach.dump(location_ids))
        Audit.record!(db, organisation_id:, user_id:, action: same ? "member.locations_changed" : "member.role_changed",
                          target: member[:email],
                          detail: { from: member[:role], to: role,
                                    locations: location_ids && Reach.names(db, organisation_id, location_ids).values })
      end
    end

    # Members may always remove themselves, except the last owner.
    def remove(db, user_id:, organisation_id:, member_id:)
      change(db, user_id:, organisation_id:, member_id:, self_service: true) do |_, member|
        keep_an_owner!(db, organisation_id, member)
        db[MEMBERSHIPS].where(organisation_id:, user_id: member_id).delete
        Audit.record!(db, organisation_id:, user_id:, action: user_id == member_id ? "member.left" : "member.removed",
                          target: member[:email], detail: { role: member[:role] })
      end
    end

    def change(db, user_id:, organisation_id:, member_id:, self_service: false)
      raise NotFound, "member not found" unless [organisation_id, member_id].all? { Jwallet::Shared::Ids.uuid?(it) }

      Jwallet::Shared::Db.transaction(db) do
        db[ORGANISATIONS].where(id: organisation_id).for_update.first
        role = if self_service && user_id == member_id
                 Access.role!(db, user_id:, organisation_id:)
               else
                 Access.require!(db, "team.manage", user_id:, organisation_id:)
               end
        member = db[MEMBERSHIPS].join(USERS, id: :user_id).where(organisation_id:, user_id: member_id)
                                .select(:role, :location_ids, :email).first or raise NotFound, "member not found"
        raise NotAllowed, "only an owner can change another owner" unless Roles.may_assign?(role, member[:role])

        yield role, member
      end
      nil
    end

    def keep_an_owner!(db, organisation_id, member)
      return unless member[:role] == "OWNER"
      return if db[MEMBERSHIPS].where(organisation_id:, role: "OWNER").count > 1

      raise Conflict.new("make someone else an owner first", code: "last_owner")
    end

    private_class_method :change, :keep_an_owner!
  end
end
