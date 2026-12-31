# frozen_string_literal: true

require "securerandom"

module Subscriptions
  # A buyer joins a plan: a free trial starts, or the first period is paid.
  class Join
    # Final for the key: a buyer told no must not be charged later.
    REFUSALS = { Refused => %i[code], Ledger::InsufficientFunds => %i[ledger_account_id], Orders::NotPayable => %i[message],
                 Wallet::InvalidRequest => %i[message], **Risk::REFUSALS }.freeze
    # Names the index: while there are few subscriptions, the database would
    # rather read the one on the plan from end to end, and then two people who
    # join at the same moment wait for each other.
    BY_BUYER = Sequel.lit("subscriptions.subscriptions@subscriptions_by_buyer").freeze

    def initialize(db, now:)
      @db = db
      @now = now
    end

    def offer(plan, buyer_id)
      trial = plan[:trial_days].positive? && !tried_before?(plan, buyer_id)
      first_charge_at = trial ? @now + (plan[:trial_days] * Periods::DAY) : @now
      { plan:, open: Plans.open?(@db, plan), trial:, due_today: trial ? 0 : plan[:amount], first_charge_at:,
        next_charge_at: trial ? first_charge_at : Periods.after(@now, plan, 1), mine: mine(plan, buyer_id)&.fetch(:id) }
    end

    def call(actor:, key:, plan_id:, buyer_id:, method:, due_today:, card_id: nil)
      Collect.check_method!(method, card_id)
      open_wallet(plan_id, buyer_id) if method == "WALLET"
      params = { plan_id:, buyer_id:, method:, card_id:, due_today: }
      risk = Collect.check(@db, actor:, key:, plan: due_today.positive? && find_plan(plan_id), buyer_id:, method:, card_id:)
      result = Idempotency.settle(@db, actor:, operation: "subscriptions.join", key:, params:, refusals: REFUSALS) do
        plan = @db[PLANS].where(id: plan_id).for_share.first if Jwallet::Shared::Ids.uuid?(plan_id)
        raise NotFound, "plan #{plan_id} not found" unless plan

        BuyerAccounts.find!(@db, buyer_id)
        check!(plan, buyer_id, card_id, due_today)
        start(plan, risk, buyer_id:, method:, card_id:)
      end
      risk.record(result.dig("attempt", "attempt_id"))
      result
    end

    private

    # Later payments happen inside a transaction, which is no place to open one.
    def open_wallet(plan_id, buyer_id)
      BuyerAccounts.find!(@db, buyer_id)
      currency = @db[PLANS].where(id: plan_id).get(:currency) if Jwallet::Shared::Ids.uuid?(plan_id)
      Wallet.open(@db, owner_id: buyer_id, currency:) if currency
    end

    def check!(plan, buyer_id, card_id, due_today)
      raise Refused, "plan_closed" unless plan[:status] == "ACTIVE" && Features.use?("subscriptions", plan[:merchant_id])
      raise Refused, "already_joined" if mine(plan, buyer_id)
      raise Refused, "offer_changed" unless due_today == offer(plan, buyer_id)[:due_today]

      Merchants.lock_payable!(@db, plan[:merchant_id])
      SavedPaymentMethods.find!(@db, buyer_id:, id: card_id) if card_id
    rescue SavedPaymentMethods::NotFound
      raise Refused, "card_unusable"
    end

    def find_plan(id) = Jwallet::Shared::Ids.uuid?(id) ? @db[PLANS].where(id:).first : nil

    def start(plan, risk, **buyer)
      record = insert(plan, trial: offer(plan, buyer[:buyer_id])[:trial], **buyer)
      attempt = record.status == "TRIALING" ? greet(record) : first_payment(record, risk)
      { "subscription_id" => record.row[:id], "attempt" => attempt }
    end

    def insert(plan, trial:, **buyer)
      first_paid = trial ? @now + (plan[:trial_days] * Periods::DAY) : @now
      period = trial ? [@now, first_paid] : Periods.bounds(plan, anchor_at: @now, anchor_number: 1, number: 1)
      row = @db[TABLE].returning.insert(id: SecureRandom.uuid, plan_id: plan[:id], merchant_id: plan[:merchant_id], **buyer,
                                        status: trial ? "TRIALING" : "JOINING", anchor_at: first_paid, period_start: period[0],
                                        period_end: period[1], created_at: @now).first
      Record.new(@db, row)
    end

    def greet(record)
      record.update
      News.event(@db, "created", record)
      News.email(@db, "started", record, record.row[:id], trial_until: record.row[:period_end])
      nil
    end

    def first_payment(record, risk)
      Bill.new(@db, now: @now).open(record, number: 1)
      Collect.new(@db).call(record, with_buyer: true, risk:)
    end

    # On this plan, or on the way to it. One subscription at a time, by its id:
    # asked for several at once the database may read every open charge, and
    # then this waits for everybody else who is joining.
    def mine(plan, buyer_id)
      theirs(buyer_id).exclude(status: "CANCELED").all.find do |row|
        [row[:plan_id], row[:next_plan_id]].include?(plan[:id]) ||
          @db[CHARGES].where(subscription_id: row[:id], status: "OPEN").get(:plan_id) == plan[:id]
      end
    end

    def tried_before?(plan, buyer_id)
      !theirs(buyer_id).where(merchant_id: plan[:merchant_id])
                       .where(Sequel.lit("cancel_reason IS DISTINCT FROM 'first_payment_failed'")).empty?
    end

    def theirs(buyer_id) = @db.from(BY_BUYER).where(Jwallet::Shared::Ids.uuid?(buyer_id) ? { buyer_id: } : false)
  end
end
