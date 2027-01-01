# frozen_string_literal: true

require "digest"
require "json"
require "securerandom"

# Merchants: who can sell through J-Wallet and on what terms. Stripe Connect
# onboarding, verification and product eligibility are in Onboarding.
module Merchants
  TABLE = Sequel[:onboarding][:merchants]
  API_KEYS = Sequel[:onboarding][:api_keys]
  MODES = %w[TEST LIVE].freeze
  SECRET_PREFIXES = { "TEST" => "sk_test_", "LIVE" => "sk_live_" }.freeze
  MAX_ACTIVE_KEYS = 25
  USE_RECORDED_EVERY = 5 * 60 # seconds
  NOT_EXPIRED = Sequel.lit("(expires_at IS NULL OR expires_at > now())")
  PAYABLE_SQL = <<~SQL
    SELECT m.*,
           a.stripe_account_id, a.capabilities, a.requirements, a.payouts_enabled,
           (SELECT COALESCE(jsonb_agg(jsonb_build_object('product', r.product, 'reason', r.reason) ORDER BY r.created_at), '[]')
              FROM onboarding.restrictions AS r
             WHERE r.merchant_id = m.id AND r.lifted_at IS NULL)::STRING AS restrictions
      FROM onboarding.merchants AS m
      LEFT JOIN onboarding.connected_accounts AS a ON a.merchant_id = m.id
     WHERE m.id = :merchant_id
       FOR SHARE OF m
  SQL

  PAYABLE_ALL_SQL = <<~SQL
    SELECT m.*, a.stripe_account_id, a.capabilities, a.requirements, a.payouts_enabled,
           r.product AS restricted_product, r.reason AS restricted_reason, r.created_at AS restricted_at
      FROM %s
     INNER LOOKUP JOIN onboarding.merchants AS m ON m.id = v.c0
      LEFT LOOKUP JOIN onboarding.connected_accounts AS a ON a.merchant_id = v.c0
      LEFT LOOKUP JOIN onboarding.restrictions AS r ON r.merchant_id = v.c0 AND r.lifted_at IS NULL
       FOR SHARE OF m
  SQL

  class NotFound < StandardError; end
  class InvalidRequest < StandardError; end
  # The secret is unknown or revoked, or its merchant is not ACTIVE.
  class Unauthenticated < StandardError; end
  class LiveModeClosed < StandardError; end
  class TooManyKeys < StandardError; end
  # The shop's money is kept on another database cluster, or is on its way
  # there. Nothing was changed. Placement finds the right one.
  class Elsewhere < StandardError; end

  module_function

  # Creates a merchant once per idempotency key. Returns {"merchant_id" => ...}.
  def create(db, actor:, key:, name:, fee_bps:)
    raise InvalidRequest, "name is required" if name.to_s.strip.empty?
    raise InvalidRequest, "fee_bps must be between 0 and 10000" unless fee_bps.is_a?(Integer) && fee_bps.between?(0, 10_000)

    Jwallet::Shared::Db.transaction(db) do
      Idempotency.run(db, actor:, operation: "merchants.create", key:, params: { name:, fee_bps: }) do
        merchant_id = Jwallet::Shared::Ids.lasting
        db[TABLE].insert(id: merchant_id, name:, fee_bps:)
        { "merchant_id" => merchant_id }
      end
    end
  end

  def find!(db, merchant_id)
    raise NotFound, "merchant #{merchant_id} not found" unless Jwallet::Shared::Ids.uuid?(merchant_id)

    db[TABLE].where(id: merchant_id).first or raise NotFound, "merchant #{merchant_id} not found"
  end

  # Where the shop's clock is, as an IANA name: its days, reports and opening hours follow it.
  def set_time_zone!(db, merchant_id:, time_zone:)
    known = TZInfo::Timezone.all_identifiers.include?(time_zone)
    raise InvalidRequest, "time_zone must be a name like Asia/Singapore" unless known

    db[TABLE].where(id: find!(db, merchant_id)[:id]).update(time_zone:)
  end

  # For use inside a transaction that pays the merchant: takes a shared lock
  # on the merchant row so a suspension waits for in-flight payments, and
  # checks the merchant is ACTIVE. Returns the row.
  def lock_active!(db, merchant_id)
    Jwallet::Shared::Db.require_transaction!(db)
    merchant = db[TABLE].where(id: merchant_id).for_share.first or raise NotFound, "merchant #{merchant_id} not found"
    check_active!(merchant)
    merchant
  end

  # The same shared lock for changing a shop's money when it need not be
  # ACTIVE, as for a refund.
  def lock_here!(db, merchant_id)
    Jwallet::Shared::Db.require_transaction!(db)
    raise Elsewhere, merchant_id unless db[TABLE].where(id: merchant_id).for_share.get(:lives_here)
  end

  # Ids of the shops that live on another cluster, for sweeps to leave out.
  def elsewhere(db) = db[TABLE].where(Sequel.lit("NOT lives_here")).select(:id)

  # Adds an organisation's merchant, in the caller's transaction. Returns its id.
  def add!(db, organisation_id:, mode:, name:, fee_bps:)
    Jwallet::Shared::Db.require_transaction!(db)
    id = Jwallet::Shared::Ids.lasting
    db[TABLE].insert(id:, organisation_id:, mode:, name:, fee_bps:)
    id
  end

  # Live keys work only on a deployment that has opened live payments.
  def live_mode? = ENV["JWALLET_LIVE_MODE"] == "1"

  def check_active!(merchant)
    raise Elsewhere, merchant[:id] unless merchant[:lives_here]
    raise InvalidRequest, "merchant #{merchant[:id]} is #{merchant[:status]}" unless merchant[:status] == "ACTIVE"
  end
  private_class_method :check_active!

  # Issues a secret API key. Returns {"api_key_id", "secret"}; the secret is
  # not stored and cannot be shown again.
  def create_api_key(db, merchant_id:, name: "")
    Jwallet::Shared::Db.transaction(db) { add_api_key!(db, merchant_id:, name:) }
  end

  # create_api_key for a caller that is already in a transaction. A key that
  # replaces another does not count against the limit.
  def add_api_key!(db, merchant_id:, name:, created_by: nil, replacing: false)
    Jwallet::Shared::Db.require_transaction!(db)
    merchant = find!(db, merchant_id)
    raise LiveModeClosed, "live payments are not open yet" if merchant[:mode] == "LIVE" && !live_mode?
    if !replacing && active_keys(db, merchant_id).count >= MAX_ACTIVE_KEYS
      raise TooManyKeys, "you have #{MAX_ACTIVE_KEYS} keys, the most allowed; revoke one first"
    end

    prefix = SECRET_PREFIXES.fetch(merchant[:mode])
    secret = "#{prefix}#{SecureRandom.alphanumeric(43)}" # 43 base62 chars ~ 256 bits
    api_key_id = SecureRandom.uuid
    db[API_KEYS].insert(id: api_key_id, merchant_id:, name:, created_by:, prefix: secret[0, prefix.length + 4],
                        secret_hash: Sequel.blob(secret_hash(secret)))
    announce_api_key(db, merchant, api_key_id, secret[0, prefix.length + 4])
    { "api_key_id" => api_key_id, "secret" => secret }
  end

  # Keys that work now, newest first. Never includes a secret or its hash.
  def list_api_keys(db, merchant_id:)
    active_keys(db, merchant_id).reverse(:created_at, :id)
                                .select(:id, :name, :prefix, :created_at, :last_used_at, :expires_at).all
                                .map { it.transform_keys(&:to_s) }
  end

  # Issues a replacement with the same name and lets the old key work for
  # grace_seconds more. Returns [old key row, {"api_key_id", "secret"}].
  def roll_api_key!(db, merchant_id:, api_key_id:, grace_seconds:, created_by: nil)
    old = locked_key!(db, merchant_id, api_key_id)
    raise InvalidRequest, "this key was already rolled or revoked" if old[:revoked_at] || old[:expires_at]

    expire = grace_seconds.zero? ? { revoked_at: Sequel::CURRENT_TIMESTAMP } : { expires_at: Time.now + grace_seconds }
    db[API_KEYS].where(id: old[:id]).update(expire)
    [old, add_api_key!(db, merchant_id:, name: old[:name], created_by:, replacing: true)]
  end

  # Returns {"merchant_id", "api_key_id", "mode", "expires_at"} for a live
  # key of an ACTIVE merchant.
  def authenticate(db, secret:)
    raise Unauthenticated, "invalid API key" unless secret.is_a?(String) && secret.start_with?(*SECRET_PREFIXES.values)

    row = db[API_KEYS].join(TABLE, id: :merchant_id)
                      .where(secret_hash: Sequel.blob(secret_hash(secret)), revoked_at: nil, status: "ACTIVE")
                      .where(NOT_EXPIRED)
                      .select(Sequel[:api_keys][:id], :merchant_id, :mode, :expires_at, :last_used_at).first
    raise Unauthenticated, "invalid API key" if row.nil? || (row[:mode] == "LIVE" && !live_mode?)

    record_use(db, row)
    { "merchant_id" => row[:merchant_id], "api_key_id" => row[:id], "mode" => row[:mode], "expires_at" => row[:expires_at] }
  end

  # The merchant's keys, not counting rolled ones in their grace period.
  def api_key_count(db, merchant_id) = db[API_KEYS].where(merchant_id:, revoked_at: nil, expires_at: nil).count

  # Revoking twice is a no-op.
  def revoke_api_key(db, merchant_id:, api_key_id:)
    Jwallet::Shared::Db.transaction(db) { revoke_api_key!(db, merchant_id:, api_key_id:) }
    nil
  end

  # revoke_api_key for a caller that is already in a transaction. Returns the
  # key's row.
  def revoke_api_key!(db, merchant_id:, api_key_id:)
    key = locked_key!(db, merchant_id, api_key_id)
    db[API_KEYS].where(id: key[:id], revoked_at: nil).update(revoked_at: Sequel::CURRENT_TIMESTAMP)
    key
  end

  def active_keys(db, merchant_id) = db[API_KEYS].where(merchant_id:, revoked_at: nil).where(NOT_EXPIRED)

  def locked_key!(db, merchant_id, api_key_id)
    Jwallet::Shared::Db.require_transaction!(db)
    missing = NotFound.new("api key #{api_key_id} not found")
    raise missing unless [api_key_id, merchant_id].all? { Jwallet::Shared::Ids.uuid?(it) }

    db[API_KEYS].where(id: api_key_id, merchant_id:).for_update.first or raise missing
  end

  # Good to a few minutes, so a busy key does not write on every lookup.
  def record_use(db, key)
    return if key[:last_used_at] && key[:last_used_at] > Time.now - USE_RECORDED_EVERY

    db[API_KEYS].where(id: key[:id]).update(last_used_at: Sequel::CURRENT_TIMESTAMP)
  end

  # Tells the people behind the shop, so a key they did not create stands out.
  def announce_api_key(db, merchant, api_key_id, prefix)
    Jwallet::Mailer::Contacts.merchant_emails(db, merchant[:id]).each do |email|
      Jwallet::Mailer.enqueue(db, template: "api_key_created", to: email, dedupe_key: "api_key_created/#{api_key_id}/#{email}",
                                  owner: "merchant:#{merchant[:id]}", data: { merchant: merchant[:name], prefix: })
    end
  end

  def secret_hash(secret) = Digest::SHA256.digest(secret)
  private_class_method :secret_hash, :active_keys, :locked_key!, :record_use, :announce_api_key

  # lock_active! plus the platform's accept_payments decision: the merchant
  # must have finished Stripe onboarding, with no restriction on payments.
  # For any code that is about to take money for the merchant. Raises
  # Onboarding::NotEligible with the reasons.
  # The connected account and restrictions come with the merchant row in one
  # statement, because every order and payment asks.
  def lock_payable!(db, merchant_id)
    Jwallet::Shared::Db.require_transaction!(db)
    raise NotFound, "merchant #{merchant_id} not found" unless Jwallet::Shared::Ids.uuid?(merchant_id)

    row = db.fetch(PAYABLE_SQL, merchant_id:).first or raise NotFound, "merchant #{merchant_id} not found"
    payable!(db, row, JSON.parse(row.delete(:restrictions), symbolize_names: true))
  end

  # The same for a transaction that pays many merchants: a Bulk::Reading of
  # {id => row}, with the error instead of the row for one that may not be paid.
  def lock_payable_all(db, merchant_ids)
    Jwallet::Shared::Db.require_transaction!(db)
    ids = merchant_ids.uniq.sort
    return Jwallet::Shared::Bulk::Reading.of(nil) { {} } if ids.empty?

    sql = format(PAYABLE_ALL_SQL, Jwallet::Shared::Bulk.rows_sql(db, ["UUID"], ids.zip))
    Jwallet::Shared::Bulk::Reading.of(sql) do |rows|
      rows.group_by { it[:id] }.transform_values { payable_or_error(db, it) }
    end
  end

  # rows: one merchant's, once for each of its restrictions.
  def payable_or_error(db, rows)
    restrictions = rows.select { it[:restricted_at] }.sort_by { it[:restricted_at] }
                       .map { { product: it[:restricted_product], reason: it[:restricted_reason] } }
    payable!(db, rows.first.except(:restricted_product, :restricted_reason, :restricted_at), restrictions)
  rescue Elsewhere, NotFound, InvalidRequest, Onboarding::NotEligible => e
    e
  end
  private_class_method :payable_or_error

  # The merchant's part of a row that also has its connected account's.
  def payable!(db, row, restrictions)
    account = row.slice(:stripe_account_id, :capabilities, :requirements, :payouts_enabled)
    merchant = row.except(*account.keys)
    check_active!(merchant)
    Onboarding.require_eligible!(db, merchant[:id], "accept_payments", facts: { merchant:, account:, restrictions: })
    merchant
  end
  private_class_method :payable!

  # Where and whether a merchant can be paid out. nil when the merchant has
  # no Stripe connected account yet. bank is what Onboarding.payout_account
  # says. Gate payouts on "eligible", the
  # platform's decision, not on Stripe's payouts_enabled alone.
  def payout_destination(db, merchant_id)
    status = Onboarding.status(db, merchant_id)
    return nil unless status["stripe_account_id"]

    decision = status["eligibility"].fetch("receive_payouts")
    { stripe_account_id: status["stripe_account_id"], payouts_enabled: status["payouts_enabled"],
      eligible: decision["eligible"], reasons: decision["reasons"], bank: Onboarding.payout_account(db, merchant_id) }
  end
end
