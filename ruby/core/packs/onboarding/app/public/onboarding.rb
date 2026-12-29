# frozen_string_literal: true

require "json"
require "securerandom"
require "time"

# Merchant onboarding through Stripe Connect.
#
# The merchant's legal entity, its representative and other people, and the
# products it requests are separate records. Stripe collects and verifies the
# evidence on its hosted onboarding form; core keeps only the outcome Stripe
# reports (capabilities and requirements) and decides for itself which
# products a merchant may use (Eligibility). Core never calls Stripe: the
# MerchantOnboarding workflow does, through the Stripe bridge, and reports
# back through record_connected_account and apply_account.
module Onboarding
  LEGAL_ENTITIES = Sequel[:onboarding][:legal_entities]
  PEOPLE = Sequel[:onboarding][:people]
  CAPABILITY_REQUESTS = Sequel[:onboarding][:capability_requests]
  ACCOUNTS = Sequel[:onboarding][:connected_accounts]
  PAYOUT_ACCOUNTS = Sequel[:onboarding][:payout_accounts]
  RESTRICTIONS = Sequel[:onboarding][:restrictions]

  # Merchant-visible events go where the merchant webhook dispatcher reads.
  EVENTS_TOPIC = "jwallet.payments.v1"

  BUSINESS_TYPES = %w[individual company non_profit government_entity].freeze
  RELATIONSHIPS = %w[owner director executive].freeze
  CAPABILITIES = %w[card_payments transfers].freeze
  # Separate charges and transfers (ADR 0006): a connected account only ever
  # receives transfers, so that capability is always requested.
  REQUIRED_CAPABILITIES = %w[transfers].freeze

  class InvalidRequest < StandardError; end
  class NotSubmitted < StandardError; end
  class AlreadySubmitted < StandardError; end
  class Conflict < StandardError; end

  # A product the merchant may not use now; reasons says why.
  class NotEligible < StandardError
    attr_reader :reasons

    def initialize(product, reasons)
      @reasons = reasons
      super("merchant may not #{product.tr('_', ' ')}: #{reasons.join(', ')}")
    end
  end

  module_function

  # Records the merchant's application once per idempotency key: the legal
  # entity, its representative, other people and the capabilities requested.
  # Then the MerchantOnboarding workflow creates the Stripe account.
  # Returns {"merchant_id" => ..., "status" => "ACCOUNT_PENDING"}.
  def submit_application(db, actor:, key:, application:)
    Application.new(db).call(actor:, key:, application:)
  end

  # What the workflow needs to create the merchant's connected account.
  # Includes stripe_account_id when it already exists, so a rerun skips the
  # create; idempotency_key is durable, so a retried create returns the same
  # Stripe account.
  def connected_account_request(db, merchant_id)
    merchant = Merchants.find!(db, merchant_id)
    entity = db[LEGAL_ENTITIES].where(merchant_id:).first or raise NotSubmitted, "merchant #{merchant_id} has not applied"
    account = db[ACCOUNTS].where(merchant_id:).first
    {
      "merchant_id" => merchant_id, "idempotency_key" => account[:create_key],
      "stripe_account_id" => account[:stripe_account_id], "business_name" => merchant[:name],
      "legal_name" => entity[:legal_name], "business_type" => entity[:business_type], "country" => entity[:country],
      "email" => entity[:support_email], "requested_capabilities" => requested_capabilities(db, merchant_id)
    }
  end

  # Stores the Stripe account id once. A second, different id means two
  # Stripe accounts exist for one merchant, which must never be papered over.
  def record_connected_account(db, merchant_id:, stripe_account_id:)
    raise InvalidRequest, "stripe_account_id must start with acct_" unless stripe_account_id.to_s.start_with?("acct_")

    Jwallet::Shared::Db.transaction(db) do
      account = db[ACCOUNTS].where(merchant_id:).for_update.first or raise NotSubmitted, "merchant #{merchant_id} has not applied"
      next if account[:stripe_account_id] == stripe_account_id
      raise Conflict, "merchant #{merchant_id} already has #{account[:stripe_account_id]}" if account[:stripe_account_id]

      db[ACCOUNTS].where(merchant_id:).update(stripe_account_id:, updated_at: Sequel::CURRENT_TIMESTAMP)
      emit(db, merchant_id, "merchant.connected_account_created", stripe_account_id:)
    end
    status(db, merchant_id)
  end

  # Applies what Stripe says about the account now. The snapshot is the whole
  # account state read at observed_at (ISO 8601), so applying it twice, or
  # out of order, is safe: an older snapshot than the one stored is ignored.
  # Emits merchant.verification_updated when the status or a decision changes.
  def apply_account(db, snapshot:, observed_at:)
    AccountSync.new(db).call(snapshot:, observed_at: Time.iso8601(observed_at.to_s))
  rescue ArgumentError => e
    raise InvalidRequest, e.message
  end

  # Sandbox only: verifies the merchant with a synthetic Stripe account so
  # tests and load runs can take payments. Returns the merchant's status.
  def verify_for_test(db, actor:, key:, merchant_id:)
    TestVerification.new(db).call(actor:, key:, merchant_id:)
  end

  def merchant_id_for_account(db, stripe_account_id)
    db[ACCOUNTS].where(stripe_account_id:).get(:merchant_id)
  end

  # The bank account or debit card Stripe pays the merchant on:
  # {id:, kind:, name:, last4:, instant:, since:, changed_at:}, or nil until
  # an account snapshot has named one.
  def payout_account(db, merchant_id)
    row = db[PAYOUT_ACCOUNTS].where(merchant_id:).first or return nil
    { id: row[:external_account_id], **row.slice(:kind, :name, :last4, :instant, :since, :changed_at) }
  end

  # The merchant's onboarding state, what it must do next and what it may do.
  def status(db, merchant_id)
    merchant = Merchants.find!(db, merchant_id)
    account = db[ACCOUNTS].where(merchant_id:).first
    restrictions = active_restrictions(db, merchant_id)
    snapshot = account && account[:observed_at] && snapshot_of(account)
    {
      "merchant_id" => merchant_id,
      "livemode" => merchant[:mode] == "LIVE",
      "submitted" => !account.nil?,
      "stripe_account_id" => account&.dig(:stripe_account_id),
      "verification_status" => account ? account[:verification_status] : "NOT_SUBMITTED",
      "charges_enabled" => account ? account[:charges_enabled] : false,
      "payouts_enabled" => account ? account[:payouts_enabled] : false,
      "capabilities" => snapshot ? snapshot["capabilities"] : {},
      "next_actions" => Verification.next_actions(snapshot),
      "current_deadline" => snapshot&.dig("requirements", "current_deadline"),
      "eligibility" => Eligibility.decide(merchant:, account:, restrictions:),
      "restrictions" => restrictions.map { |r| restriction_view(r) }
    }
  end

  # For code that is about to let the merchant use a product, inside its own
  # transaction. Raises NotEligible with the reasons.
  # facts: what Eligibility.decide needs (merchant:, account:, restrictions:)
  # when the caller has already read them, which saves reading them again.
  def require_eligible!(db, merchant_id, product, facts: nil)
    raise InvalidRequest, "unknown product #{product}" unless Eligibility::PRODUCTS.include?(product)

    facts ||= { merchant: Merchants.find!(db, merchant_id), account: db[ACCOUNTS].where(merchant_id:).first,
                restrictions: active_restrictions(db, merchant_id) }
    decision = Eligibility.decide(**facts).fetch(product)
    raise NotEligible.new(product, decision["reasons"]) unless decision["eligible"]

    true
  end

  # Ops stops one product for a merchant, once per key. The shop sees the
  # reason; note is for staff only. Returns the restriction.
  def restrict(db, actor:, key:, merchant_id:, product:, reason:, note: "")
    raise InvalidRequest, "unknown product #{product}" unless Eligibility::PRODUCTS.include?(product)
    raise InvalidRequest, "reason is required" if reason.to_s.strip.empty?

    Merchants.find!(db, merchant_id)
    Jwallet::Shared::Db.transaction(db) do
      Idempotency.run(db, actor:, operation: "onboarding.restrict", key:, params: { merchant_id:, product:, reason:, note: }) do
        id = SecureRandom.uuid
        db[RESTRICTIONS].insert(id:, merchant_id:, product:, reason:, note:, created_by: actor)
        emit(db, merchant_id, "merchant.restriction_added", restriction_id: id, product:, reason:)
        audit(db, "merchant.restricted", actor, merchant_id, restriction_id: id, product:, reason:)
        restriction_view(db[RESTRICTIONS].where(id:).first)
      end
    end
  end

  # Lifts a restriction. Lifting one already lifted returns it unchanged.
  def lift_restriction(db, actor:, restriction_id:)
    raise InvalidRequest, "restriction_id must be a UUID" unless Jwallet::Shared::Ids.uuid?(restriction_id)

    Jwallet::Shared::Db.transaction(db) do
      row = db[RESTRICTIONS].where(id: restriction_id).for_update.first or raise InvalidRequest,
                                                                                 "restriction #{restriction_id} not found"
      unless row[:lifted_at]
        db[RESTRICTIONS].where(id: restriction_id).update(lifted_by: actor, lifted_at: Sequel::CURRENT_TIMESTAMP)
        emit(db, row[:merchant_id], "merchant.restriction_lifted", restriction_id:, product: row[:product])
        audit(db, "merchant.restriction_lifted", actor, row[:merchant_id], restriction_id:, product: row[:product])
      end
      restriction_view(db[RESTRICTIONS].where(id: restriction_id).first)
    end
  end

  def requested_capabilities(db, merchant_id)
    db[CAPABILITY_REQUESTS].where(merchant_id:).order(:capability).select_map(:capability)
  end

  def active_restrictions(db, merchant_id)
    db[RESTRICTIONS].where(merchant_id:, lifted_at: nil).order(:created_at).all
  end

  def snapshot_of(account)
    {
      "id" => account[:stripe_account_id], "charges_enabled" => account[:charges_enabled],
      "payouts_enabled" => account[:payouts_enabled], "details_submitted" => account[:details_submitted],
      "capabilities" => Eligibility.parse(account[:capabilities]), "requirements" => Eligibility.parse(account[:requirements])
    }
  end

  def emit(db, merchant_id, event_type, **payload)
    Jwallet::Shared::Outbox.append(db, topic: EVENTS_TOPIC, partition_key: merchant_id, event_type:,
                                       payload: { merchant_id:, **payload })
  end

  def audit(db, action, actor, merchant_id, **details)
    Audit.record(db, action:, actor_type: "operator", actor_id: actor, target: "merchant:#{merchant_id}", details:)
  end

  def restriction_view(row)
    {
      "restriction_id" => row[:id], "product" => row[:product], "reason" => row[:reason],
      "created_by" => row[:created_by], "lifted" => !row[:lifted_at].nil?
    }
  end
  private_class_method :audit, :restriction_view
end
