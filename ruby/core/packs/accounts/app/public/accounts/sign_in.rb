# frozen_string_literal: true

require "digest"
require "openssl"
require "securerandom"

module Accounts
  # Passwordless sign-in, with the same limits as buyer sign-in: codes last
  # ten minutes, allow five guesses and work once; an address gets five codes
  # per fifteen minutes and, after twenty wrong guesses in a day, no more.
  module SignIn
    CODES = Sequel[:accounts][:sign_in_codes]
    CODE_TTL = 10 * 60
    MAX_ATTEMPTS = 5
    MAX_CODES = 5
    CODE_WINDOW = 15 * 60
    MAX_DAILY_FAILURES = 20
    EXPIRED = "this code has expired; request a new one"

    class CodeInvalid < Error; CODE = "code_invalid"; end
    class CodeExpired < Error; CODE = "code_expired"; end

    module_function

    # Returns {"sign_in_id", "code", "expires_at"}, the same whether or not
    # the address has an account.
    def start(db, email:)
      email = Accounts.normalize_email(email)
      id = SecureRandom.uuid
      code = format("%06d", SecureRandom.random_number(1_000_000))
      expires_at = Time.now + CODE_TTL
      Jwallet::Shared::Db.transaction(db) do
        check_limits!(db, email)
        db[CODES].insert(id:, email:, code_hash: Sequel.blob(hash(id, code)), expires_at:)
        Mailer.sign_in_code(db, sign_in_id: id, email:, code:)
      end
      { "sign_in_id" => id, "code" => code, "expires_at" => expires_at }
    end

    # Returns {"user" => {...}, "created" => bool, "token" => session token,
    # "expires_at"}. A wrong guess commits before CodeInvalid is raised, so it
    # counts even though the call fails.
    def verify(db, sign_in_id:, code:, user_agent: "", ip: "")
      raise CodeExpired, EXPIRED unless Jwallet::Shared::Ids.uuid?(sign_in_id)
      raise CodeInvalid, "enter the six-digit code" unless code.is_a?(String) && code.match?(/\A\d{6}\z/)

      outcome, value = Jwallet::Shared::Db.transaction(db) do
        outcome, value = check_code(db, sign_in_id, code)
        next [outcome, value] unless outcome == :ok

        user, created = Users.find_or_create!(db, email: value)
        db[USERS].where(id: user["id"]).update(last_sign_in_at: Sequel.function(:now))
        [:ok, { "user" => user, "created" => created }.merge(Sessions.create!(db, user_id: user["id"], user_agent:, ip:))]
      end
      case outcome
      when :ok then value
      when :expired then raise CodeExpired, EXPIRED
      else wrong_code!(value)
      end
    end

    def check_limits!(db, email)
      codes = db[CODES].where(email:)
      if codes.where { created_at > Sequel.lit("now() - ?::INTERVAL", "#{CODE_WINDOW} seconds") }.count >= MAX_CODES
        raise RateLimited, "too many codes for this address; wait a few minutes"
      end

      failures = codes.where { created_at > Sequel.lit("now() - INTERVAL '24 hours'") }.sum(:attempts).to_i
      raise RateLimited, "too many wrong codes for this address; try again tomorrow" if failures >= MAX_DAILY_FAILURES
    end

    # [:ok, email], [:expired] or [:invalid, guesses left].
    def check_code(db, sign_in_id, code)
      row = db[CODES].where(id: sign_in_id).select_append(Sequel.lit("expires_at <= now()").as(:expired)).for_update.first
      return [:expired] if row.nil? || row[:consumed_at] || row[:expired] || row[:attempts] >= MAX_ATTEMPTS

      unless OpenSSL.fixed_length_secure_compare(row[:code_hash].to_s, hash(sign_in_id, code))
        db[CODES].where(id: sign_in_id).update(attempts: Sequel[:attempts] + 1)
        return [:invalid, MAX_ATTEMPTS - row[:attempts] - 1]
      end

      # This code and any older ones for the address stop working.
      db[CODES].where(email: row[:email], consumed_at: nil).update(consumed_at: Sequel.function(:now))
      [:ok, row[:email]]
    end

    def wrong_code!(left)
      raise CodeExpired, "too many wrong codes; request a new one" if left <= 0

      raise CodeInvalid, "that code is not right; #{left} #{left == 1 ? 'try' : 'tries'} left"
    end

    def hash(id, code) = Digest::SHA256.digest("jwallet-team-sign-in:#{id}:#{code}")

    private_class_method :check_limits!, :check_code, :wrong_code!, :hash
  end
end
