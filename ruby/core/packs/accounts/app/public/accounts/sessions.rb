# frozen_string_literal: true

require "digest"
require "securerandom"

module Accounts
  # Dashboard sessions. The token is random and only its hash is stored, so
  # sessions can be listed and revoked one by one.
  module Sessions
    TABLE = Sequel[:accounts][:sessions]
    TOKEN_PREFIX = "ses_"
    TTL = 14 * 86_400
    IDLE_TTL = 24 * 3600
    # last_seen_at is written at most this often per session.
    SEEN_EVERY = 5 * 60

    module_function

    # Returns {"token", "session_id", "expires_at"}; the token is not stored.
    def create!(db, user_id:, user_agent: "", ip: "")
      Jwallet::Shared::Db.require_transaction!(db)
      token = "#{TOKEN_PREFIX}#{SecureRandom.alphanumeric(43)}" # ~256 bits
      id = SecureRandom.uuid
      expires_at = Time.now + TTL
      db[TABLE].insert(id:, user_id:, token_hash: Sequel.blob(hash(token)), expires_at:,
                       user_agent: user_agent.to_s.scrub[0, 300], ip: ip.to_s[0, 64])
      { "token" => token, "session_id" => id, "expires_at" => expires_at }
    end

    # Resolves a token. With a merchant_id, also what the user may do for that
    # merchant now. Returns {"session_id", "user", "access" => nil | {...}}.
    def authenticate(db, token:, merchant_id: nil)
      row = live_row(db, token) or raise Unauthenticated, "sign in again"
      touch(db, row)
      { "session_id" => row[:session_id],
        "user" => { "id" => row[:user_id], "email" => row[:email], "name" => row[:name], "created_at" => row[:created_at] },
        "access" => merchant_id.to_s.empty? ? nil : access!(db, row[:user_id], merchant_id) }
    end

    def list(db, user_id:)
      active(db[TABLE].where(user_id:)).reverse(:last_seen_at).limit(50).all.map do |row|
        { "id" => row[:id], "user_agent" => row[:user_agent], "ip" => row[:ip], "created_at" => row[:created_at],
          "last_seen_at" => row[:last_seen_at] }
      end
    end

    # Ends one of the user's sessions, or all of them without a session_id. Notifications on those devices stop too.
    def revoke(db, user_id:, session_id: nil)
      scope = db[TABLE].where(user_id:, revoked_at: nil)
      if session_id
        raise NotFound, "session not found" unless Jwallet::Shared::Ids.uuid?(session_id)

        scope = scope.where(id: session_id)
      end
      Jwallet::Shared::Db.transaction(db) do
        ended = scope.returning(:id).update(revoked_at: Sequel.function(:now)).map { it[:id] }
        Jwallet::Mailer::Push::Devices.remove_sessions(db, ended)
        Jwallet::Mailer::Push::Devices.remove_all(db, "user:#{user_id}") unless session_id
      end
      nil
    end

    def live_row(db, token)
      return unless token.is_a?(String) && token.start_with?(TOKEN_PREFIX)

      active(db[TABLE]).join(USERS, id: :user_id).where(token_hash: Sequel.blob(hash(token)))
                       .select(Sequel[:sessions][:id].as(:session_id), :user_id, :last_seen_at, :email, :name,
                               Sequel[:users][:created_at]).first
    end

    def active(scope)
      scope.where(revoked_at: nil).where(Sequel.lit("expires_at > now() AND last_seen_at > now() - ?::INTERVAL",
                                                    "#{IDLE_TTL} seconds"))
    end

    def touch(db, row)
      return if row[:last_seen_at] > Time.now - SEEN_EVERY

      db[TABLE].where(id: row[:session_id]).update(last_seen_at: Sequel.function(:now))
    end

    # The rules decide what is left to do at a merchant that is not active, so its status goes along.
    def access!(db, user_id, merchant_id)
      raise NotFound, "merchant not found" unless Jwallet::Shared::Ids.uuid?(merchant_id)

      row = db[MEMBERSHIPS].join(Merchants::TABLE, organisation_id: :organisation_id)
                           .where(user_id:, Sequel[:merchants][:id] => merchant_id)
                           .select(Sequel[:memberships][:organisation_id], :role, :location_ids, :mode, :status).first
      raise NotFound, "merchant not found" unless row
      raise NotFound, "live mode is not open" if row[:mode] == "LIVE" && !Merchants.live_mode?

      { "organisation_id" => row[:organisation_id], "merchant_id" => merchant_id, "mode" => row[:mode], "role" => row[:role],
        "location_ids" => Reach.load(row[:location_ids]), "status" => row[:status],
        "permissions" => Jwallet::Policy.member(row[:role], shop_active: row[:status] == "ACTIVE").permissions }
    end

    def hash(token) = Digest::SHA256.digest(token)

    private_class_method :live_row, :active, :touch, :access!, :hash
  end
end
