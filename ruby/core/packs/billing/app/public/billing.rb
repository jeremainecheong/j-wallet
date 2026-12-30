# frozen_string_literal: true

require "json"
require "securerandom"
require "time"

# How J-Wallet charges its merchants.
#
# A billing account is the customer: an organisation, or a merchant without
# one. It has a plan, and its merchants' payments count as its usage. Stripe Billing collects the monthly price
# and the overage; this module decides what the account is entitled to from
# what Stripe reports (apply_subscription), so core never waits on Stripe.
# Falling behind on a bill costs a merchant its plan, never its payments.
module Billing
  PLANS = Sequel[:billing][:plans]
  ACCOUNTS = Sequel[:billing][:accounts]
  PERIODS = Sequel[:billing][:periods]
  USAGE_DAILY = Sequel[:billing][:usage_daily]
  USAGE_ROLLUPS = Sequel[:billing][:usage_rollups]
  RATE_CHANGES = Sequel[:billing][:rate_changes]
  INVOICES = Sequel[:billing][:invoices]

  EVENTS_TOPIC = "jwallet.payments.v1"
  LIMITS = %w[webhook_endpoints api_keys team_members].freeze

  class NotFound < StandardError; end
  class InvalidRequest < StandardError; end
  # Stripe reported something that contradicts what is recorded.
  class Conflict < StandardError; end

  # The plan allows no more of something. Callers show the message as is.
  class LimitReached < StandardError
    def initialize(plan_name, limit, maximum)
      super("The #{plan_name} plan includes up to #{maximum} #{limit.tr('_', ' ')}. Upgrade your plan to add more.")
    end
  end

  module_function

  # The plans on sale now, cheapest position first.
  def plans(db) = Catalog.current(db)

  # Everything the billing page shows for the merchant's account. used says
  # how many of a limit are taken for things other modules own, for example
  # {"webhook_endpoints" => 2}.
  def overview(db, merchant_id, used: {})
    Overview.new(db).call(Accounts.for_merchant(db, merchant_id), merchant_id, used:)
  end

  # Opens a new organisation's account on the free plan and puts the plan's
  # rates on its merchants. Runs in the transaction that creates them.
  def enrol!(db, organisation_id:)
    Jwallet::Shared::Db.require_transaction!(db)
    Accounts.start(db, organisation_id)
    Rates.new(db).apply_plan(Accounts.lock!(db, organisation_id), Catalog.free(db), reason: "signed up")
  end

  # What the shop pays per payment.
  def rates(db, merchant_id) = Rates.of(Merchants.find!(db, merchant_id))

  def account_id_for(db, merchant_id) = Accounts.for_merchant(db, merchant_id)[:id]

  def merchant_ids(db, account_id) = Accounts.merchant_ids(db, account_id)

  # Newest first.
  def invoices(db, merchant_id, limit: 12)
    account = Accounts.for_merchant(db, merchant_id)
    db[INVOICES].where(account_id: account[:id]).exclude(status: "DRAFT")
                .reverse(:issued_at, :stripe_invoice_id).limit(limit.clamp(1, 100)).map { Invoices.to_h(it) }
  end

  # What must happen in Stripe for the account to move to a plan (PlanChange).
  def plan_change(db, account_id:, plan_code:) = PlanChange.new(db).call(account_id:, plan_code:)

  # The Stripe ids the workflows need to read the account's state again.
  def stripe_refs(db, account_id)
    Accounts.find!(db, account_id).slice(:stripe_customer_id, :stripe_subscription_id, :checkout_session_id)
            .transform_keys(&:to_s).merge("account_id" => account_id)
  end

  def record_customer(db, account_id:, stripe_customer_id:)
    raise InvalidRequest, "stripe_customer_id must start with cus_" unless stripe_customer_id.to_s.start_with?("cus_")

    Jwallet::Shared::Db.transaction(db) do
      account = Accounts.lock!(db, account_id)
      existing = account[:stripe_customer_id]
      raise Conflict, "account #{account_id} already has #{existing}" if existing && existing != stripe_customer_id

      db[ACCOUNTS].where(id: account_id).update(stripe_customer_id:) unless existing
    end
    stripe_refs(db, account_id)
  end

  # At most one checkout is open per account, so it cannot subscribe twice.
  def record_checkout(db, account_id:, checkout_session_id:)
    Accounts.find!(db, account_id)
    db[ACCOUNTS].where(id: account_id).update(checkout_session_id:)
    stripe_refs(db, account_id)
  end

  # Applies the subscription as Stripe showed it at observed_at. Safe to
  # repeat and to run out of order. Returns the account's state, or nil when
  # the subscription is not one of ours.
  def apply_subscription(db, snapshot:, observed_at:)
    SubscriptionSync.new(db).call(snapshot:, observed_at: Time.iso8601(observed_at.to_s))
  rescue ArgumentError => e
    raise InvalidRequest, e.message
  end

  # Mirrors an invoice and, once it is paid, books the money. nil when the
  # invoice is not one of ours.
  def apply_invoice(db, snapshot:, observed_at:)
    Invoices.new(db).apply(snapshot:, observed_at: Time.iso8601(observed_at.to_s))
  rescue ArgumentError => e
    raise InvalidRequest, e.message
  end

  # Overage of finished periods that is not on an invoice yet.
  def usage_charges(db, account_id) = UsageCharges.new(db).due(account_id)

  def record_usage_charge(db, period_id:, stripe_invoice_item_id:)
    UsageCharges.new(db).billed(period_id:, stripe_invoice_item_id:)
  end

  # Accounts whose Stripe state may be out of date (a missed webhook) or that
  # have overage waiting. Read only.
  def accounts_to_sync(db, limit: 500)
    stale = db[ACCOUNTS].exclude(stripe_subscription_id: nil)
                        .where { (current_period_end < now.function) | (observed_at < Sequel.lit("now() - INTERVAL '1 day'")) }
                        .limit(limit).select_map(:id)
    (stale | db[PERIODS].where(status: "CLOSED").limit(limit).distinct.select_map(:account_id)).first(limit)
  end

  # Stores finished days of usage for up to limit merchants. Returns how many
  # merchants it moved forward; call again until 0.
  def roll_up_usage(db, limit: 100) = Usage.roll_up(db, limit:)

  # Call before adding one more of something the plan limits, with how many
  # there are now. Inside a transaction it also makes concurrent callers
  # queue, so two of them cannot both take the last place. account_id is an
  # organisation's id, or account_id_for a merchant.
  def require_within_limit!(db, account_id, limit, current)
    raise InvalidRequest, "unknown limit #{limit}" unless LIMITS.include?(limit)

    account = db.in_transaction? ? Accounts.lock!(db, account_id) : Accounts.find!(db, account_id)
    plan = Catalog.find!(db, account[:plan_id])
    maximum = plan["limits"][limit]
    raise LimitReached.new(plan["name"], limit, maximum) if maximum && current >= maximum
  end

  # Rates agreed with one customer, outside any plan. They stay through plan
  # changes until clear_custom_rates.
  def set_custom_rates(db, actor:, merchant_id:, rates:, reason:)
    Rates.new(db).customise(actor:, merchant_id:, rates:, reason:)
  end

  def clear_custom_rates(db, actor:, merchant_id:, reason:)
    Rates.new(db).clear(actor:, merchant_id:, reason:)
  end
end
