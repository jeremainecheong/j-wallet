# frozen_string_literal: true

module Billing
  # Turns the state of a Stripe subscription into the account's plan.
  #
  # The snapshot is the whole subscription as read at one moment, and the
  # outcome depends only on it and on the plan in force, so webhooks may
  # arrive late, twice or out of order:
  # - a price above the current plan's applies at once (an upgrade is paid
  #   for before Stripe changes the price);
  # - a price below it in the same period is a scheduled downgrade, and
  #   applies when a new period starts;
  # - cancel_at_period_end schedules the free plan;
  # - a subscription that ended puts the account on the free plan now.
  class SubscriptionSync
    LIVE = %w[active trialing past_due].freeze
    LOOKUP_KEY = /\Ajwallet_(?<code>[a-z0-9_]+)_v(?<version>\d+)\z/

    def self.lookup_key(code, version) = "jwallet_#{code}_v#{version}"

    def initialize(db)
      @db = db
    end

    def call(snapshot:, observed_at:)
      account_id = account_id_of(snapshot) or return
      Jwallet::Shared::Db.transaction(@db) do
        account = Accounts.lock!(@db, account_id)
        next state(account_id) unless applies?(account, snapshot, observed_at)

        LIVE.include?(snapshot["status"]) ? live(account, snapshot, observed_at) : ended(account, observed_at)
        state(account_id)
      end
    end

    private

    def account_id_of(snapshot)
      id = snapshot["account_id"]
      id = nil unless Jwallet::Shared::Ids.uuid?(id) && @db[ACCOUNTS].where(id:).any?
      id || @db[ACCOUNTS].where(stripe_subscription_id: snapshot.fetch("id")).get(:id)
    end

    def applies?(account, snapshot, observed_at)
      return false if account[:observed_at] && observed_at < account[:observed_at]
      return true if account[:stripe_subscription_id] == snapshot["id"]

      live = LIVE.include?(snapshot["status"])
      if live && account[:stripe_subscription_id]
        raise Conflict, "account #{account[:id]} has #{account[:stripe_subscription_id]} and #{snapshot['id']}, both live"
      end
      live # an ended subscription the account no longer has changes nothing
    end

    def live(account, snapshot, observed_at)
      starts_at = Time.at(snapshot.fetch("current_period_start")).utc
      current = Catalog.find!(@db, account[:plan_id])
      priced = plan_of(snapshot)
      new_period = account[:current_period_start] != starts_at
      plan = new_period || priced["monthly_price"] > current["monthly_price"] ? priced : current
      # A new version at the same price in the same period is not a change.
      pending = snapshot["cancel_at_period_end"] ? Catalog.free(@db) : priced
      update(account, plan, observed_at,
             pending_plan_id: (pending["id"] unless pending["id"] == plan["id"]),
             stripe_subscription_id: snapshot.fetch("id"), stripe_customer_id: snapshot.fetch("customer"),
             checkout_session_id: nil, subscription_status: snapshot.fetch("status").upcase,
             current_period_start: starts_at, current_period_end: Time.at(snapshot.fetch("current_period_end")).utc,
             **card(snapshot["card"]))
      record_period(account[:id], plan, starts_at, Time.at(snapshot.fetch("current_period_end")).utc)
    end

    def ended(account, observed_at)
      # A subscription stopped early is billed for the usage up to then.
      @db[PERIODS].where(account_id: account[:id], status: "OPEN").where { (starts_at < observed_at) & (ends_at > observed_at) }
                  .update(ends_at: observed_at)
      close_periods(account[:id])
      update(account, Catalog.free(@db), observed_at, pending_plan_id: nil, stripe_subscription_id: nil,
                                                      subscription_status: nil, current_period_start: nil, current_period_end: nil)
    end

    def update(account, plan, observed_at, **fields)
      @db[ACCOUNTS].where(id: account[:id])
                   .update(plan_id: plan["id"], observed_at:, updated_at: Sequel::CURRENT_TIMESTAMP, **fields)
      if plan["id"] != account[:plan_id]
        Rates.new(@db).apply_plan(account, plan, reason: "moved to #{plan['name']}")
        emit(account[:id], "billing.plan_changed", plan: plan["code"])
      end
      return unless fields[:subscription_status] == "PAST_DUE" && account[:subscription_status] != "PAST_DUE"

      emit(account[:id], "billing.payment_failed", plan: plan["code"])
    end

    # An upgrade changes the plan of the period it happens in, so its usage is
    # measured against the bigger allowance.
    def record_period(account_id, plan, starts_at, ends_at)
      close_periods(account_id, except: starts_at)
      changed = @db[PERIODS].where(account_id:, starts_at:, status: "OPEN").update(plan_id: plan["id"], ends_at:)
      return if changed.positive?

      @db[PERIODS].insert_conflict(target: %i[account_id starts_at])
                  .insert(id: SecureRandom.uuid, account_id:, plan_id: plan["id"], starts_at:, ends_at:)
    end

    def close_periods(account_id, except: nil)
      open = @db[PERIODS].where(account_id:, status: "OPEN")
      open = open.exclude(starts_at: except) if except
      open.update(status: "CLOSED")
    end

    def plan_of(snapshot)
      key = LOOKUP_KEY.match(snapshot.fetch("price_lookup_key").to_s) or
        raise InvalidRequest, "price #{snapshot['price_lookup_key'].inspect} is not a J-Wallet plan"
      Catalog.by_version!(@db, key[:code], Integer(key[:version]))
    end

    def card(card)
      card ||= {}
      { card_brand: card["brand"], card_last4: card["last4"], card_exp_month: card["exp_month"], card_exp_year: card["exp_year"] }
    end

    def emit(account_id, event_type, **payload)
      Accounts.merchant_ids(@db, account_id).each do |merchant_id|
        Jwallet::Shared::Outbox.append(@db, topic: EVENTS_TOPIC, partition_key: merchant_id, event_type:,
                                            payload: { merchant_id:, **payload })
      end
    end

    def state(account_id)
      account = Accounts.find!(@db, account_id)
      { "account_id" => account_id, "plan" => Catalog.find!(@db, account[:plan_id])["code"],
        "subscription_status" => account[:subscription_status],
        "has_usage_to_bill" => @db[PERIODS].where(account_id:, status: "CLOSED").any? }
    end
  end
end
