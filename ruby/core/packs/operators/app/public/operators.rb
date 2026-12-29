# frozen_string_literal: true

require "digest"
require "securerandom"

# Staff accounts for the ops console. Operators are created on the command
# line (bin/operator), never over the network, and sign in with a generated
# password plus an authenticator code. Sessions live here, stored hashed, so
# they can be ended at once.
module Operators
  TABLE = Sequel[:ops][:operators]
  SESSIONS = Sequel[:ops][:operator_sessions]
  ROLES = %w[VIEWER OPERATOR ADMIN].freeze

  MAX_FAILURES = 5
  LOCK_SECONDS = 15 * 60
  SESSION_SECONDS = 8 * 60 * 60
  IDLE_SECONDS = 30 * 60
  # last_seen_at is only written this often, to keep reads cheap.
  TOUCH_SECONDS = 60
  EMAIL = /\A[^@\s]+@[^@\s]+\z/

  class InvalidRequest < StandardError; end
  class NotFound < StandardError; end
  # Wrong email, password or code, or a locked or disabled account. Always
  # the same message, so it says nothing about which.
  class SignInRefused < StandardError; end
  # No such session, or it has ended.
  class Unauthenticated < StandardError; end

  module_function

  # Returns {"operator_id", "password", "totp_uri"}. The password and the
  # authenticator secret are shown once.
  def create(db, email:, name:, role:, actor: "cli")
    email = email.to_s.strip.downcase
    raise InvalidRequest, "enter a valid email address" unless email.length <= 254 && EMAIL.match?(email)
    raise InvalidRequest, "name is required" if name.to_s.strip.empty?
    raise InvalidRequest, "role must be one of #{ROLES.join(', ')}" unless ROLES.include?(role)

    id = SecureRandom.uuid
    credentials, columns = new_credentials(id, email)
    Jwallet::Shared::Db.transaction(db) do
      db[TABLE].insert(id:, email:, name: name.strip, role:, **columns)
      Audit.record(db, action: "operator.created", actor_type: "service", actor_id: actor, target: "operator:#{id}",
                       details: { role: })
    end
    { "operator_id" => id }.merge(credentials)
  rescue Sequel::UniqueConstraintViolation
    raise InvalidRequest, "#{email} is already an operator"
  end

  # New password and authenticator secret; ends every session and any lock.
  def reset_credentials(db, email:, actor: "cli")
    row = find_by_email!(db, email)
    credentials, columns = new_credentials(row[:id], row[:email])
    Jwallet::Shared::Db.transaction(db) do
      db[TABLE].where(id: row[:id]).update(**columns, totp_last_step: 0, failed_attempts: 0, locked_until: nil)
      end_sessions(db, row[:id])
      Audit.record(db, action: "operator.credentials_reset", actor_type: "service", actor_id: actor,
                       target: "operator:#{row[:id]}")
    end
    { "operator_id" => row[:id] }.merge(credentials)
  end

  # Ends the operator's access and every session.
  def disable(db, email:, actor: "cli")
    row = find_by_email!(db, email)
    Jwallet::Shared::Db.transaction(db) do
      db[TABLE].where(id: row[:id]).update(status: "DISABLED")
      end_sessions(db, row[:id])
      Audit.record(db, action: "operator.disabled", actor_type: "service", actor_id: actor, target: "operator:#{row[:id]}")
    end
    nil
  end

  def list(db)
    db[TABLE].order(:email).select(:id, :email, :name, :role, :status, :last_sign_in_at).all
  end

  # Returns {"token", "expires_at", "operator"}. A failure is committed and
  # audited before SignInRefused is raised, so guesses always count. The slow
  # password hash runs before the row is locked.
  def sign_in(db, email:, password:, code:, ip: nil, now: Time.now)
    email = email.to_s.strip.downcase
    row = db[TABLE].where(email:).first
    password_ok = Password.match?(row, password)
    session = Jwallet::Shared::Db.transaction(db) do
      locked = row && db[TABLE].where(id: row[:id]).for_update.first
      step = accepted_step(locked, code, password_ok, now)
      if step
        db[TABLE].where(id: locked[:id]).update(totp_last_step: step, failed_attempts: 0, locked_until: nil)
        open_in_transaction(db, locked, via: "password+totp", ip:)
      else
        refuse(db, locked, email, ip, now)
        nil
      end
    end
    session or raise SignInRefused, "email, password or code is not right"
  end

  # Starts a session for a caller that has already established who the
  # operator is. sign_in is the only path to it over the network; via is
  # recorded in the audit log. Returns {"token", "expires_at", "operator"}.
  def open_session(db, operator_id:, via:, ip: nil)
    Jwallet::Shared::Db.transaction(db) do
      row = db[TABLE].where(id: operator_id, status: "ACTIVE").first or raise NotFound, "operator #{operator_id} not found"
      open_in_transaction(db, row, via:, ip:)
    end
  end

  # The operator behind a live session. Given an operation, records that the
  # operator viewed it.
  def authenticate(db, token:, operation: nil, target: nil, ip: nil)
    row = live_session(db, token) or raise Unauthenticated, "sign in to continue"
    db[SESSIONS].where(token_hash: row[:token_hash]).update(last_seen_at: Sequel::CURRENT_TIMESTAMP) if row[:stale]
    unless operation.to_s.empty?
      Audit.record(db, action: "console.viewed", actor_type: "operator", actor_id: row[:operator_id], target:, ip:,
                       details: { actor_name: row[:name], operation: operation.to_s[0, 100] })
    end
    to_h(row.merge(id: row[:operator_id]))
  end

  # Ending a session twice, or one that never existed, is a no-op.
  def sign_out(db, token:, ip: nil)
    Jwallet::Shared::Db.transaction(db) do
      ended = db[SESSIONS].where(token_hash: token_hash(token), revoked_at: nil).returning(:operator_id)
                          .update(revoked_at: Sequel::CURRENT_TIMESTAMP)
      next if ended.empty?

      Audit.record(db, action: "operator.signed_out", actor_type: "operator", actor_id: ended.first[:operator_id], ip:)
    end
    nil
  end

  def new_credentials(id, email)
    password = Password.generate
    secret = Totp.generate_secret
    salt, hash = Password.digest(password)
    sealed = Jwallet::Shared::FieldCipher.default.encrypt([secret].pack("m0"), context: totp_context(id))
    [{ "password" => password, "totp_uri" => Totp.uri(secret, email:) },
     { password_salt: Sequel.blob(salt), password_hash: Sequel.blob(hash), totp_secret: sealed }]
  end

  # The authenticator step to spend when everything checks out, else nil. A
  # locked account refuses even the right password.
  def accepted_step(row, code, password_ok, now)
    return unless row && password_ok && row[:status] == "ACTIVE"
    return if row[:locked_until] && row[:locked_until] > now

    secret = Jwallet::Shared::FieldCipher.default.decrypt(row[:totp_secret], context: totp_context(row[:id])).unpack1("m0")
    Totp.matching_step(secret, code, last_step: row[:totp_last_step], now:)
  end

  def refuse(db, row, email, ip, now)
    locked = row && row[:locked_until] && row[:locked_until] > now
    if row && !locked
      failures = row[:failed_attempts] + 1
      lock = failures >= MAX_FAILURES
      db[TABLE].where(id: row[:id]).update(failed_attempts: lock ? 0 : failures,
                                           locked_until: lock ? now + LOCK_SECONDS : nil)
    end
    Audit.record(db, action: "operator.sign_in_refused", actor_type: "anonymous", target: row && "operator:#{row[:id]}", ip:,
                     details: { email: email[0, 254], locked: locked ? true : false })
  end

  def open_in_transaction(db, row, via:, ip:)
    token = "ops_#{SecureRandom.urlsafe_base64(32)}"
    expires_at = db[SESSIONS].returning(:expires_at).insert(
      token_hash: token_hash(token), operator_id: row[:id],
      expires_at: Sequel.lit("now() + ?::INTERVAL", "#{SESSION_SECONDS} seconds")
    ).first.fetch(:expires_at)
    db[TABLE].where(id: row[:id]).update(last_sign_in_at: Sequel::CURRENT_TIMESTAMP)
    Audit.record(db, action: "operator.signed_in", actor_type: "operator", actor_id: row[:id], ip:,
                     details: { actor_name: row[:name], via: })
    { "token" => token, "expires_at" => expires_at, "operator" => to_h(row) }
  end

  def live_session(db, token)
    s = Sequel[:operator_sessions]
    db[SESSIONS].join(TABLE, id: :operator_id)
                .where(token_hash: token_hash(token), revoked_at: nil, status: "ACTIVE")
                .where { s[:expires_at] > Sequel.function(:now) }
                .where { s[:last_seen_at] > Sequel.lit("now() - ?::INTERVAL", "#{IDLE_SECONDS} seconds") }
                .select(:token_hash, :operator_id, :email, :name, :role)
                .select_append((s[:last_seen_at] < Sequel.lit("now() - ?::INTERVAL", "#{TOUCH_SECONDS} seconds")).as(:stale))
                .first
  end

  def end_sessions(db, operator_id)
    db[SESSIONS].where(operator_id:, revoked_at: nil).update(revoked_at: Sequel::CURRENT_TIMESTAMP)
  end

  def find_by_email!(db, email)
    db[TABLE].where(email: email.to_s.strip.downcase).first or raise NotFound, "no operator uses #{email}"
  end

  def to_h(row) = { "operator_id" => row[:id], "email" => row[:email], "name" => row[:name], "role" => row[:role] }
  def token_hash(token) = Sequel.blob(Digest::SHA256.digest(token.to_s))
  def totp_context(id) = "operators.totp_secret:#{id}"

  private_class_method :new_credentials, :accepted_step, :refuse, :open_in_transaction, :live_session, :end_sessions,
                       :find_by_email!, :to_h, :token_hash, :totp_context
end
