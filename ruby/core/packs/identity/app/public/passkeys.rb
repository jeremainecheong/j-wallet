# frozen_string_literal: true

require "forwardable"
require "json"
require "securerandom"
require "uri"
require "webauthn"

# Signing in with a face, finger or screen lock instead of an emailed code.
# The device proves it holds the private key by signing a random challenge, and
# only does so for our own web address, so a lookalike site gets nothing.
#
# Every passkey must check the person (user verification), not only that someone
# touched the device: it opens a wallet.
module Passkeys
  KEYS = Sequel[:identity][:passkeys]
  CHALLENGES = Sequel[:identity][:passkey_challenges]

  CHALLENGE_TTL = 5 * 60
  MAX_PER_BUYER = 10
  MAX_NAME = 40

  # The answer does not check out: another site, another challenge, an unknown passkey, or a copy.
  class Refused < StandardError; end
  # Too late, or used before.
  class Expired < StandardError; end
  class TooMany < StandardError; end

  module_function

  # {"challenge_id", "options_json"} for the browser to make a passkey.
  def start_setup(db, buyer_id:)
    account = BuyerAccounts.find!(db, buyer_id)
    options = relying_party.options_for_registration(
      user: { id: WebAuthn.standard_encoder.encode(buyer_id), name: account["email"], display_name: account["email"] },
      exclude: credential_ids(db, buyer_id), attestation: "none",
      # Kept on the device itself, so signing in needs no email address first.
      authenticator_selection: { resident_key: "required", require_resident_key: true, user_verification: "required" }
    )
    keep(db, "ADD", buyer_id, options)
  end

  # Checks what the browser made and keeps it. Returns the passkey, and mails the buyer.
  def add(db, buyer_id:, challenge_id:, credential_json:, name:)
    challenge = take(db, "ADD", buyer_id, challenge_id)
    made = checked { relying_party.verify_registration(parse(credential_json), challenge, user_verification: true) }
    id = SecureRandom.uuid
    Jwallet::Shared::Db.transaction(db) do
      account = BuyerAccounts.lock!(db, buyer_id)
      raise TooMany, "an account holds #{MAX_PER_BUYER} passkeys at most" if db[KEYS].where(buyer_id:).count >= MAX_PER_BUYER

      name = name.to_s.strip[0, MAX_NAME]
      name = "Passkey" if name.empty?
      kept = db[KEYS].insert_conflict(target: :credential_id).returning(:id)
                     .insert(id:, buyer_id:, name:, credential_id: made.id, public_key: made.public_key,
                             sign_count: Integer(made.sign_count))
      raise Refused, "that passkey is already in use" if kept.empty?

      BuyerAccounts.notify(db, account, "passkey_added", id, device: name)
    end
    list(db, buyer_id:).find { it["id"] == id }
  end

  # For signing in. With a buyer_id only that buyer's passkeys are accepted.
  def start_sign_in(db, buyer_id: nil)
    allow = buyer_id ? credential_ids(db, buyer_id) : []
    raise Refused, "this account has no passkey" if buyer_id && allow.empty?

    keep(db, "USE", buyer_id, relying_party.options_for_authentication(allow:, user_verification: "required"))
  end

  # Returns the account whose passkey answered.
  def verify(db, challenge_id:, credential_json:, buyer_id: nil)
    challenge = take(db, "USE", buyer_id, challenge_id)
    answer = parse(credential_json)
    Jwallet::Shared::Db.transaction(db) do
      key = db[KEYS].where(credential_id: answer["id"].to_s).for_update.first
      raise Refused, "we do not know that passkey" if key.nil? || (buyer_id && key[:buyer_id] != buyer_id)

      used, = checked do
        relying_party.verify_authentication(answer, challenge, public_key: key[:public_key], sign_count: key[:sign_count],
                                                               user_verification: true)
      end
      db[KEYS].where(id: key[:id]).update(sign_count: Integer(used.sign_count), last_used_at: Sequel.function(:now))
      db[BuyerAccounts::ACCOUNTS].where(buyer_id: key[:buyer_id]).update(last_sign_in_at: Sequel.function(:now))
      BuyerAccounts.signed_in(db, BuyerAccounts.find_row!(db, key[:buyer_id]))
      BuyerAccounts.find!(db, key[:buyer_id])
    end
  end

  def list(db, buyer_id:)
    return [] unless Jwallet::Shared::Ids.uuid?(buyer_id)

    rows = db[KEYS].where(buyer_id:).order(:created_at, :id).select(:id, :name, :created_at, :last_used_at)
    rows.map { it.transform_keys(&:to_s) }
  end

  def remove(db, buyer_id:, id:)
    Jwallet::Shared::Db.transaction(db) do
      account = BuyerAccounts.lock!(db, buyer_id)
      gone = Jwallet::Shared::Ids.uuid?(id) ? db[KEYS].where(buyer_id:, id:).returning(:name).delete.first : nil
      BuyerAccounts.notify(db, account, "passkey_removed", id, device: gone[:name]) if gone
    end
    list(db, buyer_id:)
  end

  # Passkeys belong to one web address: the one people open the app at.
  def relying_party
    origin = ENV.fetch("WEB_BASE_URL", "http://localhost:3000").chomp("/")
    WebAuthn::RelyingParty.new(allowed_origins: [origin], id: URI(origin).host, name: "jwallet")
  end

  def credential_ids(db, buyer_id) = db[KEYS].where(buyer_id:).order(:created_at).select_map(:credential_id)

  def keep(db, purpose, buyer_id, options)
    id = SecureRandom.uuid
    db[CHALLENGES].insert(id:, purpose:, buyer_id:, challenge: options.challenge,
                          expires_at: Sequel.lit("now() + ?::INTERVAL", "#{CHALLENGE_TTL} seconds"))
    { "challenge_id" => id, "options_json" => JSON.generate(options.as_json) }
  end

  # The challenge, which nobody can answer again. It must be for the same buyer it was made for.
  def take(db, purpose, buyer_id, id)
    asked = db[CHALLENGES].where(id:, purpose:).returning(:challenge, :buyer_id, Sequel.lit("expires_at > now() AS live"))
    row = asked.delete.first if Jwallet::Shared::Ids.uuid?(id)
    raise Expired, "that took too long; try again" unless row && row[:live] && row[:buyer_id] == buyer_id

    row[:challenge]
  end

  def parse(json)
    parsed = JSON.parse(json.to_s)
    parsed.is_a?(Hash) ? parsed : raise(Refused, "that passkey could not be read")
  rescue JSON::ParserError
    raise Refused, "that passkey could not be read"
  end

  # A malformed answer raises all sorts of errors inside the library; all of them mean no.
  def checked
    yield
  rescue StandardError => e
    raise Refused, "that passkey did not check out (#{e.class.name.split('::').last})"
  end

  private_class_method :relying_party, :credential_ids, :keep, :take, :parse, :checked
end
