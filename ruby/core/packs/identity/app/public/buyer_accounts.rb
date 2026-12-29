# frozen_string_literal: true

require "digest"
require "openssl"
require "securerandom"

# Buyer accounts and passwordless sign-in: the buyer types their email, gets a
# six-digit code, and types it back. Like a consumer wallet, there is no
# password to leak or reset.
#
# Codes are stored hashed, expire after ten minutes, allow five guesses and
# work once. Five codes per address per fifteen minutes stops a caller from
# rotating codes to get unlimited guesses.
module BuyerAccounts
  ACCOUNTS = Sequel[:identity][:buyer_accounts]
  CODES = Sequel[:identity][:sign_in_codes]

  SIGN_IN = "sign_in"
  CODE_TTL = 10 * 60
  MAX_ATTEMPTS = 5
  MAX_CODES = 5
  CODE_WINDOW = 15 * 60
  # Wrong codes an address may collect in a day before it gets no new codes.
  # Each code allows MAX_ATTEMPTS, so a guesser gets at most this many plus
  # one code's worth per day: about 25 tries at a one-in-a-million code.
  MAX_DAILY_FAILURES = 20
  EMAIL = /\A[^@\s]+@[^@\s.]+(\.[^@\s.]+)+\z/

  class InvalidRequest < StandardError; end
  class NotFound < StandardError; end
  class TooManyCodes < StandardError; end

  # A wrong code. The buyer may try again while attempts remain.
  class CodeInvalid < StandardError
    attr_reader :attempts_left

    def initialize(message = "That code is not right", attempts_left: nil)
      super(message)
      @attempts_left = attempts_left
    end
  end

  # Used, expired or out of guesses: the buyer needs a new code.
  class CodeExpired < StandardError; end

  module_function

  def normalize_email(email)
    email = email.to_s.strip.downcase
    raise InvalidRequest, "enter a valid email address" unless email.length <= 254 && EMAIL.match?(email)

    email
  end

  # Returns {"sign_in_id", "code", "expires_at"}. It answers the same whether
  # or not the address has an account, so it cannot be used to find accounts.
  def start_sign_in(db, email:) = mail_code(db, email: normalize_email(email), purpose: SIGN_IN)

  # A code for something a signed-in browser alone may not do. action names
  # it, and the code works for that and nothing else.
  def start_confirmation(db, buyer_id:, action:)
    mail_code(db, email: find_row!(db, buyer_id)[:email], purpose: action)
  end

  # Raises CodeInvalid or CodeExpired unless code is the one mailed for this buyer and action.
  def confirm!(db, buyer_id:, action:, confirmation_id:, code:)
    email = find_row!(db, buyer_id)[:email]
    use_code!(db, confirmation_id, code, purpose: action, email:) { nil }
  end

  def mail_code(db, email:, purpose:)
    id = SecureRandom.uuid
    code = format("%06d", SecureRandom.random_number(1_000_000))
    Jwallet::Shared::Db.transaction(db) do
      recent = db[CODES].where(email:).where(Sequel.lit("created_at > now() - ?::INTERVAL", "#{CODE_WINDOW} seconds")).count
      raise TooManyCodes, "too many codes for this address; wait a few minutes" if recent >= MAX_CODES

      failures = db[CODES].where(email:).where(Sequel.lit("created_at > now() - INTERVAL '24 hours'")).sum(:attempts).to_i
      raise TooManyCodes, "too many wrong codes for this address; try again tomorrow" if failures >= MAX_DAILY_FAILURES

      db[CODES].insert(id:, email:, purpose:, code_hash: Sequel.blob(code_hash(id, code)),
                       expires_at: Sequel.lit("now() + ?::INTERVAL", "#{CODE_TTL} seconds"))
      expires_at = db[CODES].where(id:).get(:expires_at)
      template, data = purpose == SIGN_IN ? ["sign_in_code", {}] : ["confirm_code", { action: purpose }]
      Jwallet::Mailer.enqueue(db, template:, to: email, dedupe_key: "#{template}/#{id}", data:, secrets: { code: }, expires_at:)
      { "sign_in_id" => id, "code" => code, "expires_at" => expires_at }
    end
  end

  # Returns {"account" => {...}, "created" => bool}. A wrong guess is
  # committed before CodeInvalid is raised, so guesses count even though the
  # call fails.
  def verify_sign_in(db, sign_in_id:, code:)
    account, created = use_code!(db, sign_in_id, code, purpose: SIGN_IN) { |email| sign_in(db, email) }
    { "account" => account, "created" => created }
  end

  # Yields the address the code was mailed to, in the transaction that uses it up.
  def use_code!(db, id, code, **mailed_for, &)
    raise CodeExpired, "this code has expired; request a new one" unless Jwallet::Shared::Ids.uuid?(id)
    raise CodeInvalid, "enter the six-digit code" unless code.is_a?(String) && code.match?(/\A\d{6}\z/)

    outcome, result = Jwallet::Shared::Db.transaction(db) { check_code(db, id, code, mailed_for, &) }
    case outcome
    when :expired then raise CodeExpired, "this code has expired; request a new one"
    when :invalid then wrong_code!(result)
    else result
    end
  end

  def check_code(db, id, code, mailed_for)
    row = db[CODES].where(id:, **mailed_for).select_append(Sequel.lit("expires_at <= now()").as(:expired)).for_update.first
    return [:expired] if row.nil? || row[:consumed_at] || row[:expired] || row[:attempts] >= MAX_ATTEMPTS

    unless OpenSSL.fixed_length_secure_compare(row[:code_hash].to_s, code_hash(id, code))
      db[CODES].where(id:).update(attempts: Sequel[:attempts] + 1)
      return [:invalid, MAX_ATTEMPTS - row[:attempts] - 1]
    end

    # This code and any older ones for the same thing stop working.
    db[CODES].where(email: row[:email], purpose: row[:purpose], consumed_at: nil).update(consumed_at: Sequel.function(:now))
    [:ok, yield(row[:email])]
  end

  def wrong_code!(left)
    raise CodeExpired, "too many wrong codes; request a new one" if left <= 0

    raise CodeInvalid.new("That code is not right. #{left} #{left == 1 ? 'try' : 'tries'} left.", attempts_left: left)
  end

  def find!(db, buyer_id) = to_hash(find_row!(db, buyer_id))

  # Revokes every session token issued until now ("sign out of all devices").
  def sign_out_everywhere!(db, buyer_id)
    find_row!(db, buyer_id)
    Jwallet::Shared::Db.transaction(db) do
      db[ACCOUNTS].where(buyer_id:).update(sessions_valid_after: Sequel.function(:now))
      Jwallet::Mailer::Push::Devices.remove_all(db, "buyer:#{buyer_id}")
      notify(db, find_row!(db, buyer_id), "signed_out_everywhere", SecureRandom.uuid)
    end
    find!(db, buyer_id)
  end

  # Emails the buyer about their account, in the caller's transaction.
  # reference names what happened, so it is mailed once.
  def notify(db, account, template, reference, **data)
    Jwallet::Mailer.enqueue(db, template:, to: account[:email], dedupe_key: "#{template}/#{reference}",
                                owner: "buyer:#{account[:buyer_id]}", data:)
  end

  # Tells the buyer when they, or somebody else, signed in from a browser this
  # account has not been used in before. In the caller's transaction.
  def signed_in(db, account)
    return unless Risk.signed_in(db, buyer_id: account[:buyer_id])

    notify(db, account, "new_browser", SecureRandom.uuid, at: Time.now.utc.iso8601)
  end

  # For sending money by email. Raises NotFound when nobody has that address.
  def find_by_email!(db, email)
    email = normalize_email(email)
    row = db[ACCOUNTS].where(email:).first or raise NotFound, "no J-Wallet account uses #{email}"
    to_hash(row)
  end

  def find_row!(db, buyer_id)
    raise NotFound, "buyer #{buyer_id} has no account" unless Jwallet::Shared::Ids.uuid?(buyer_id)

    db[ACCOUNTS].where(buyer_id:).first or raise NotFound, "buyer #{buyer_id} has no account"
  end

  # The account row, locked (saved cards).
  def lock!(db, buyer_id)
    Jwallet::Shared::Db.require_transaction!(db)
    raise NotFound, "buyer #{buyer_id} has no account" unless Jwallet::Shared::Ids.uuid?(buyer_id)

    db[ACCOUNTS].where(buyer_id:).for_update.first or raise NotFound, "buyer #{buyer_id} has no account"
  end

  def sign_in(db, email)
    new_id = SecureRandom.uuid
    created = !db[ACCOUNTS].insert_conflict(target: :email).returning(:buyer_id).insert(buyer_id: new_id, email:).empty?
    db[ACCOUNTS].where(email:).update(last_sign_in_at: Sequel.function(:now))
    row = db[ACCOUNTS].where(email:).first
    notify(db, row, "welcome", new_id) if created
    signed_in(db, row)
    [to_hash(row), created]
  end

  def to_hash(row)
    { "buyer_id" => row[:buyer_id], "email" => row[:email], "created_at" => row[:created_at],
      "sessions_valid_after" => row[:sessions_valid_after] }
  end

  def code_hash(id, code) = Digest::SHA256.digest("jwallet-sign-in:#{id}:#{code}")

  private_class_method :mail_code, :use_code!, :check_code, :wrong_code!, :sign_in, :to_hash, :code_hash
end
