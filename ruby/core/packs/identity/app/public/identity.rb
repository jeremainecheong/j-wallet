# frozen_string_literal: true

require "securerandom"
require "time"

# Buyer KYC: who the buyer says they are, what evidence checks found, and
# what J-Wallet decides they may do with their wallet.
#
# The facts are kept apart (MaplePay guide, chapter 01). A profile is what the
# buyer told us. A verification check is the outcome of one evidence check by
# Stripe Identity: the document and selfie stay at Stripe, and only the
# outcome is stored here. The tier is J-Wallet's own decision, recomputed
# from those facts whenever they change, and the wallet limits follow from
# the tier (Limits). Restrictions are a separate, ops-owned stop on one
# product. Money paths read only the decision (Identity.policy).
#
# Core never calls Stripe: the BuyerVerification workflow does, through the
# Stripe bridge, and reports back through record_verification_session and
# apply_verification.
module Identity
  PROFILES = Sequel[:identity][:buyer_profiles]
  CHECKS = Sequel[:identity][:verification_checks]
  TIERS = Sequel[:identity][:buyer_tiers]
  RESTRICTIONS = Sequel[:identity][:buyer_restrictions]

  # Buyer events share the wallet topic, keyed by buyer.
  EVENTS_TOPIC = "jwallet.ledger.v1"

  PRODUCTS = %w[top_up send_money].freeze
  OPEN_CHECK_STATUSES = %w[PENDING PROCESSING REQUIRES_INPUT].freeze

  class InvalidRequest < StandardError; end
  class NotFound < StandardError; end
  class Conflict < StandardError; end

  # Money may not move this way for this buyer now. code is stable and
  # machine-readable (see LimitExceeded::CODES); the message is for people.
  class LimitExceeded < StandardError
    CODES = %w[verification_required buyer_restricted send_limit_exceeded topup_limit_exceeded
               balance_limit_exceeded recipient_balance_limit_exceeded funds_not_cleared money_owed
               too_many_bank_topups bank_account_blocked].freeze

    attr_reader :code

    def initialize(code, message)
      raise ArgumentError, "unknown limit code #{code}" unless CODES.include?(code)

      @code = code
      super(message)
    end
  end

  module_function

  # The buyer's tier, its limits and active restrictions, for code about to
  # move the buyer's money. Two indexed reads; no evidence is read.
  def policy(db, buyer_id) = policies(db, [buyer_id]).fetch(buyer_id)

  # Identity.policy for several buyers in one statement: {buyer_id => policy}.
  # A P2P transfer needs both buyers' policies, and every statement on the
  # money path costs a round trip and CockroachDB CPU.
  def policies(db, buyer_ids)
    ids = buyer_ids.uniq
    tiers = db[TIERS].where(buyer_id: ids).select(Sequel.cast(:buyer_id, String).as(:buyer_id), Sequel.as("tier", :kind),
                                                  Sequel.as(:tier, :value))
    restrictions = db[RESTRICTIONS].where(buyer_id: ids, lifted_at: nil)
                                   .select(Sequel.cast(:buyer_id, String).as(:buyer_id), Sequel.as("restricted", :kind),
                                           Sequel.as(:product, :value))
    rows = tiers.union(restrictions, all: true, from_self: false).all.group_by { |r| r[:buyer_id].downcase }
    ids.to_h { |id| [id, policy_from(id, rows.fetch(id.to_s.downcase, []))] }
  end

  def policy_from(buyer_id, rows)
    tier = rows.find { |r| r[:kind] == "tier" }&.fetch(:value) || "UNVERIFIED"
    restricted = rows.select { |r| r[:kind] == "restricted" }.map { |r| r[:value] }.uniq
    Limits.policy(buyer_id:, tier:, restricted:)
  end

  # Buyer id => first name, for the buyers who gave one.
  def first_names(db, buyer_ids)
    return {} if buyer_ids.empty?

    db[PROFILES].where(buyer_id: buyer_ids).to_h { |row| [row[:buyer_id], Profile.view(row).fetch("first_name")] }
  end

  # Records or corrects what the buyer says about themselves, once per key.
  # Changing a verified fact (name or country) bumps the profile version, so
  # earlier checks stop counting and the buyer drops back to BASIC.
  # Returns the buyer's status.
  def submit_profile(db, actor:, key:, buyer_id:, first_name:, last_name:, country:)
    profile = Profile.validate!(buyer_id:, first_name:, last_name:, country:)
    Jwallet::Shared::Db.transaction(db) do
      Idempotency.run(db, actor:, operation: "identity.submit_profile", key:, params: profile) do
        Profile.save(db, **profile)
        { "buyer_id" => buyer_id }
      end
    end
    status(db, buyer_id)
  end

  # Opens an evidence check for the buyer's current profile, or returns the
  # one already open. What the workflow needs to create the Stripe Identity
  # session: check_id, idempotency_key (durable), and session_id once known.
  def start_verification(db, actor:, key:, buyer_id:)
    Checks.new(db).start(actor:, key:, buyer_id:)
  end

  def verification_request(db, check_id) = Checks.new(db).request(check_id)

  # Stores the Stripe verification session id once. A second, different id
  # means two sessions exist for one check, which must never be papered over.
  def record_verification_session(db, check_id:, session_id:)
    Checks.new(db).record_session(check_id:, session_id:)
  end

  # Applies what Stripe says about a verification session now. The snapshot
  # ({"id" => "vs_...", "status", "last_error" => {"code"}}) is the whole
  # session state read at observed_at (ISO 8601), so applying it twice, or
  # out of order, is safe. Returns the buyer's status.
  def apply_verification(db, snapshot:, observed_at:)
    Checks.new(db).apply(snapshot:, observed_at: Time.iso8601(observed_at.to_s))
  rescue ArgumentError => e
    raise InvalidRequest, e.message
  end

  # Sandbox only: gives the buyer a sample profile (if they have none) and a
  # verified sandbox check, so tests and load runs can move money. Transports
  # must gate this to sandbox use. Returns the buyer's status.
  def verify_for_test(db, actor:, key:, buyer_id:)
    Checks.new(db).verify_for_test(actor:, key:, buyer_id:)
  end

  def buyer_id_for_session(db, session_id)
    db[CHECKS].where(provider_ref: session_id).get(:buyer_id)
  end

  # Where the buyer stands: tier, limits, profile, latest check and what to
  # do next. Never includes evidence.
  def status(db, buyer_id)
    Jwallet::Shared::Ids.uuid?(buyer_id) or raise InvalidRequest, "buyer_id must be a UUID"
    profile = db[PROFILES].where(buyer_id:).first
    check = db[CHECKS].where(buyer_id:).order(Sequel.desc(:created_at)).first
    policy = policy(db, buyer_id)
    {
      "buyer_id" => buyer_id, "tier" => policy.tier, "limits" => policy.limits_view,
      "profile" => profile && Profile.view(profile),
      "verification" => check && Checks.view(check, profile),
      "next_action" => next_action(policy.tier, profile, check),
      "restrictions" => active_restrictions(db, buyer_id).map { |r| restriction_view(r) }
    }
  end

  # Ops stop one product for a buyer, once per key. The buyer may see the
  # reason; note is for staff only. Returns the restriction.
  def restrict(db, actor:, key:, buyer_id:, product:, reason:, note: "")
    raise InvalidRequest, "unknown product #{product}" unless PRODUCTS.include?(product)
    raise InvalidRequest, "reason is required" if reason.to_s.strip.empty?
    raise InvalidRequest, "buyer_id must be a UUID" unless Jwallet::Shared::Ids.uuid?(buyer_id)

    Jwallet::Shared::Db.transaction(db) do
      Idempotency.run(db, actor:, operation: "identity.restrict", key:, params: { buyer_id:, product:, reason:, note: }) do
        id = SecureRandom.uuid
        db[RESTRICTIONS].insert(id:, buyer_id:, product:, reason:, note:, created_by: actor)
        emit(db, buyer_id, "buyer.restriction_added", restriction_id: id, product:, reason:)
        audit(db, "buyer.restricted", actor, buyer_id, restriction_id: id, product:, reason:)
        restriction_view(db[RESTRICTIONS].where(id:).first)
      end
    end
  end

  # Lifts a restriction. Lifting one already lifted returns it unchanged.
  def lift_restriction(db, actor:, restriction_id:)
    raise InvalidRequest, "restriction_id must be a UUID" unless Jwallet::Shared::Ids.uuid?(restriction_id)

    Jwallet::Shared::Db.transaction(db) do
      row = db[RESTRICTIONS].where(id: restriction_id).for_update.first or
        raise NotFound, "restriction #{restriction_id} not found"
      unless row[:lifted_at]
        db[RESTRICTIONS].where(id: restriction_id).update(lifted_by: actor, lifted_at: Sequel::CURRENT_TIMESTAMP)
        emit(db, row[:buyer_id], "buyer.restriction_lifted", restriction_id:, product: row[:product])
        audit(db, "buyer.restriction_lifted", actor, row[:buyer_id], restriction_id:, product: row[:product])
      end
      restriction_view(db[RESTRICTIONS].where(id: restriction_id).first)
    end
  end

  def active_restrictions(db, buyer_id)
    db[RESTRICTIONS].where(buyer_id:, lifted_at: nil).order(:created_at).all
  end

  def emit(db, buyer_id, event_type, **payload)
    Jwallet::Shared::Outbox.append(db, topic: EVENTS_TOPIC, partition_key: buyer_id, event_type:,
                                       payload: { buyer_id:, **payload })
  end

  def next_action(tier, profile, check)
    return "submit_profile" unless profile
    return "none" if tier == "VERIFIED"
    return "wait" if check && check[:profile_version] == profile[:version] && check[:status] == "PROCESSING"

    "verify_identity"
  end
  private_class_method :next_action, :policy_from

  def audit(db, action, actor, buyer_id, **details)
    Audit.record(db, action:, actor_type: "operator", actor_id: actor, target: "buyer:#{buyer_id}", details:)
  end

  def restriction_view(row)
    {
      "restriction_id" => row[:id], "product" => row[:product], "reason" => row[:reason],
      "created_by" => row[:created_by], "lifted" => !row[:lifted_at].nil?
    }
  end
  private_class_method :audit, :restriction_view
end
