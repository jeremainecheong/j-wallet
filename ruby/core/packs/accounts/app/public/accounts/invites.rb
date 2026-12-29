# frozen_string_literal: true

require "digest"
require "securerandom"

module Accounts
  # Invitations to join an organisation. The link's token only shows what the
  # invitation is; accepting needs a sign-in with the invited address, so a
  # forwarded or leaked link lets nobody else in.
  module Invites
    TTL = 7 * 86_400
    # Stops the invite form from being used to send bulk mail.
    MAX_PER_DAY = 50

    module_function

    # Inviting an address again replaces its open invite, so the newest link
    # and role are the ones that count. location_ids as in Reach. Returns the
    # invite with its "token".
    def create(db, user_id:, organisation_id:, email:, role:, location_ids: nil)
      email = Accounts.normalize_email(email)
      Roles.validate!(role)
      Jwallet::Shared::Db.transaction(db) do
        actor_role = Access.require!(db, "team.manage", user_id:, organisation_id:)
        raise NotAllowed, "only an owner can invite an owner" unless Roles.may_assign?(actor_role, role)

        check!(db, organisation_id, email)
        location_ids = Reach.check!(db, organisation_id, role, location_ids)
        open_scope(db).where(organisation_id:, email:).update(revoked_at: Sequel.function(:now))
        Billing.require_within_limit!(db, organisation_id, "team_members", Members.places_taken(db, organisation_id:))
        invite = insert(db, user_id:, organisation_id:, email:, role:, location_ids: Reach.dump(location_ids))
        Audit.record!(db, organisation_id:, user_id:, action: "member.invited", target: email,
                          detail: { role:, locations: Reach.names(db, organisation_id, invite["location_ids"]).values })
        invite
      end
    end

    # Open invites, newest first; expired ones stay listed so they can be sent again.
    def list(db, user_id:, organisation_id:)
      Jwallet::Shared::Db.transaction(db) do
        Access.require!(db, "business.view", user_id:, organisation_id:)
        open_scope(db).where(organisation_id:).reverse(:created_at).all.map { view(it) }
      end
    end

    def revoke(db, user_id:, organisation_id:, invite_id:)
      Jwallet::Shared::Db.transaction(db) do
        actor_role = Access.require!(db, "team.manage", user_id:, organisation_id:)
        invite = locked!(db, invite_id, organisation_id:)
        raise NotAllowed, "only an owner can withdraw an owner's invite" unless Roles.may_assign?(actor_role, invite[:role])

        db[INVITES].where(id: invite_id).update(revoked_at: Sequel.function(:now))
        Audit.record!(db, organisation_id:, user_id:, action: "invite.revoked", target: invite[:email])
      end
      nil
    end

    # What the link's page shows before sign-in.
    def preview(db, token:)
      row = db[INVITES].join(ORGANISATIONS, id: :organisation_id).join(USERS, id: Sequel[:invites][:invited_by])
                       .where(token_hash: Sequel.blob(hash(token.to_s))).where(accepted_at: nil, revoked_at: nil)
                       .where(Sequel.lit("expires_at > now()"))
                       .select(Sequel[:invites][:id], Sequel[:invites][:email], :role, :organisation_id, :expires_at,
                               Sequel[:invites][:created_at], Sequel[:organisations][:name].as(:organisation),
                               Sequel[:users][:name].as(:inviter), Sequel[:users][:email].as(:inviter_email)).first
      raise NotFound.new("this invite has expired or was withdrawn", code: "invite_invalid") unless row

      view(row)
    end

    # Open invites sent to a signed-in user's address.
    def open_for(db, email:)
      open_scope(db).join(ORGANISATIONS, id: :organisation_id).where(email:).where(Sequel.lit("expires_at > now()"))
                    .select_all(:invites).select_append(Sequel[:organisations][:name].as(:organisation)).all.map { view(it) }
    end

    # Returns the organisation joined.
    def accept(db, user_id:, invite_id:)
      user = Users.find!(db, user_id)
      organisation_id = Jwallet::Shared::Db.transaction(db) do
        invite = locked!(db, invite_id, email: user["email"])
        raise NotFound.new("this invite has expired", code: "invite_invalid") if invite[:expired]

        Members.add!(db, organisation_id: invite[:organisation_id], user_id:, role: invite[:role],
                         location_ids: Reach.load(invite[:location_ids]))
        db[INVITES].where(id: invite_id).update(accepted_at: Sequel.function(:now))
        Audit.record!(db, organisation_id: invite[:organisation_id], user_id:, action: "member.joined",
                          target: user["email"], detail: { role: invite[:role] })
        invite[:organisation_id]
      end
      Organisations.find!(db, user_id:, organisation_id:)
    end

    def check!(db, organisation_id, email)
      if db[MEMBERSHIPS].join(USERS, id: :user_id).where(organisation_id:, email:).any?
        raise Conflict.new("#{email} is already on the team", code: "already_member")
      end

      sent = db[INVITES].where(organisation_id:).where { created_at > Sequel.lit("now() - INTERVAL '24 hours'") }.count
      raise RateLimited, "too many invites today; try again tomorrow" if sent >= MAX_PER_DAY
    end

    def insert(db, user_id:, organisation_id:, email:, role:, location_ids:)
      token = "inv_#{SecureRandom.alphanumeric(43)}"
      row = db[INVITES].returning.insert(id: SecureRandom.uuid, organisation_id:, email:, role:, location_ids:,
                                         invited_by: user_id, token_hash: Sequel.blob(hash(token)),
                                         expires_at: Time.now + TTL).first
      name, address = db[USERS].where(id: user_id).get(%i[name email])
      Mailer.invite(db, invite_id: row[:id], email:, role:, token:, inviter: name.empty? ? address : name,
                        organisation: db[ORGANISATIONS].where(id: organisation_id).get(:name))
      view(row).merge("token" => token)
    end

    # An open invite, locked. The conditions keep other tenants' invites, and
    # invites to other people, out of reach.
    def locked!(db, invite_id, **conditions)
      row = if Jwallet::Shared::Ids.uuid?(invite_id)
              open_scope(db).where(id: invite_id, **conditions)
                            .select_append(Sequel.lit("expires_at <= now()").as(:expired)).for_update.first
            end
      row or raise NotFound.new("this invite was withdrawn or already used", code: "invite_invalid")
    end

    def open_scope(db) = db[INVITES].where(accepted_at: nil, revoked_at: nil)

    def view(row)
      inviter = row[:inviter].to_s.empty? ? row[:inviter_email].to_s : row[:inviter]
      { "id" => row[:id], "organisation_id" => row[:organisation_id], "organisation" => row[:organisation].to_s,
        "email" => row[:email], "role" => row[:role], "location_ids" => Reach.load(row[:location_ids]), "inviter" => inviter,
        "created_at" => row[:created_at], "expires_at" => row[:expires_at] }
    end

    def hash(token) = Digest::SHA256.digest(token)

    private_class_method :check!, :insert, :locked!, :open_scope, :view, :hash
  end
end
