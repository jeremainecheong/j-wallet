# frozen_string_literal: true

module Subscriptions
  # A buyer moves to another plan of the same shop, in one of two ways:
  #
  # NOW: a new period of the new plan starts at once. What was paid for the old
  # one and is not used up comes off the price. The old plan stays until the
  # payment goes through, so a refused card costs nobody anything.
  #
  # PERIOD_END: the old plan runs until what is paid for is over, and the new
  # one begins there. Nothing is due today and nothing is lost.
  #
  # NOW is offered only when there is something left to pay. Going to a cheaper
  # plan early in a period would leave the shop owing the buyer money, so those
  # buyers keep the plan they paid for until it is over.
  class Switch
    WHEN = %w[NOW PERIOD_END].freeze
    # Below this a card cannot be charged.
    LEAST_DUE = Plans::MIN_AMOUNT

    # free_until: what is left of the free days on the new plan, or nil.
    Quote = Data.define(:due_today, :credit, :next_charge_at, :free_until)

    def initialize(db, now:)
      @db = db
      @now = now
    end

    # What a buyer can move to: [{plan:, now: a Quote or nil, later_at:}], cheapest first.
    def options(row)
      record = Record.new(@db, row)
      return [] if blocked(record)

      plans = @db[PLANS].where(merchant_id: row[:merchant_id], currency: record.plan[:currency])
                        .where(status: "ACTIVE", switchable: true)
                        .exclude(id: [row[:plan_id], *elsewhere(row)]).order(:amount, :id).limit(20).all
      return [] if plans.empty? || !Plans.open?(@db, plans.first)

      value = unused(record)
      plans.map { { plan: it, now: quote(record, it, value), later_at: row[:period_end] } }
    end

    # Once per idempotency key. due_today is what the buyer was shown. Returns the same as join.
    def call(actor:, key:, id:, buyer_id:, plan_id:, at:, due_today:)
      raise InvalidRequest, "when must be one of #{WHEN.join(', ')}" unless WHEN.include?(at)

      mine = Subscriptions.find_for!(@db, id, buyer_id:)
      target = Plans.find!(@db, merchant_id: mine[:merchant_id], id: plan_id)
      risk = Collect.check(@db, actor:, key:, plan: due_today.positive? && target.merge(amount: due_today),
                                **mine.slice(:buyer_id, :method, :card_id))
      result = Idempotency.settle(@db, actor:, operation: "subscriptions.switch", key:, refusals: Join::REFUSALS,
                                       params: { id:, buyer_id:, plan_id:, at:, due_today: }) do
        record = Record.lock!(@db, id)
        plan = @db[PLANS].where(id: plan_id).for_share.first
        check!(record, plan)
        attempt = at == "NOW" ? now(record, plan, due_today, risk) : later(record, plan, due_today)
        { "subscription_id" => id, "attempt" => attempt }
      end
      risk.record(result.dig("attempt", "attempt_id"))
      result
    end

    # The old plan's time is over and the new one's begins, in the caller's
    # transaction. The day of the month stays when both are paid as often.
    def self.begin_next(db, record)
      old = record.plan
      plan = record.next_plan
      often = %i[period_unit period_count]
      anchor = if old.slice(*often) == plan.slice(*often) || record.status == "TRIALING"
                 {}
               else
                 { anchor_at: record.row[:period_end], anchor_number: Bill.next_number(db, record) }
               end
      record.update(plan_id: plan[:id], next_plan_id: nil, **anchor)
    end

    # The new plan has been paid for.
    def self.paid(db, record, charge)
      from = record.plan
      # What was left of the old period has gone into the new one.
      db[CHARGES].where(subscription_id: record.row[:id], status: "PAID").exclude(id: charge[:id])
                 .where { period_end > charge[:period_start] }.update(period_end: charge[:period_start])
      # Its plan ended, which is no reason to end this one.
      stays = record.row[:ends] && record.row[:stopped_by] == "SHOP" && from[:status] == "ENDED"
      record.update(plan_id: charge[:plan_id], next_plan_id: nil, status: "ACTIVE", reminded_for: nil,
                    anchor_at: charge[:period_start], anchor_number: charge[:number],
                    period_start: charge[:period_start], period_end: charge[:period_end],
                    **(stays ? { ends: false, stopped_by: nil } : {}))
      tell(db, record, from, charge[:id], order: charge[:order_id], paid_minor: charge[:amount], credit_minor: charge[:credit])
    end

    def self.tell(db, record, from, reference, order: nil, **money)
      News.event(db, "updated", record, previous_plan: from[:id], **{ order: }.compact)
      News.email(db, "switched", record, reference, from: from[:name], next_at: record.row[:period_end], **money)
    end

    private

    def check!(record, plan)
      code = blocked(record)
      raise Refused, code if code
      raise Refused, "plan_closed" unless plan[:status] == "ACTIVE" && plan[:switchable] &&
                                          Features.use?("subscriptions", plan[:merchant_id])
      raise Refused, "already_joined" if plan[:id] == record.row[:plan_id] || elsewhere(record.row).include?(plan[:id])
      raise Refused, "not_now" if plan[:currency] != record.plan[:currency]

      Merchants.lock_payable!(@db, plan[:merchant_id])
    end

    # Why this subscription cannot move at all, or nil.
    def blocked(record)
      row = record.row
      return "payment_under_way" if record.in_flight?
      return "payment_due" if record.status == "PAST_DUE"
      return "not_now" unless %w[TRIALING ACTIVE].include?(record.status)
      # Whoever is leaving says first that they stay, unless it is the plan that is going away.
      return "not_now" if (row[:ends] || row[:pauses]) && record.plan[:status] != "ENDED"

      "not_now" if record.disputed?
    end

    # The shop's plans this buyer has, or is moving to, with another subscription.
    def elsewhere(row)
      others = @db[TABLE].where(row.slice(:buyer_id, :merchant_id)).exclude(id: row[:id]).exclude(status: "CANCELED")
      # One at a time, for the reason Join gives.
      others.select_map(%i[id plan_id next_plan_id]).flat_map do |id, *plans|
        plans << @db[CHARGES].where(subscription_id: id, status: "OPEN").get(:plan_id)
      end.compact
    end

    def quote(record, plan, value)
      free_until = free_until(record, plan)
      return Quote.new(due_today: 0, credit: 0, next_charge_at: free_until, free_until:) if free_until

      due_today = plan[:amount] - value
      return if due_today < LEAST_DUE

      Quote.new(due_today:, credit: value, next_charge_at: Periods.after(@now, plan, 1), free_until: nil)
    end

    # Free days go along, but nobody gets more of them than the new plan gives.
    def free_until(record, plan)
      return unless record.status == "TRIALING"

      ends = [record.row[:period_end], record.row[:period_start] + (plan[:trial_days] * Periods::DAY)].min
      ends if ends > @now
    end

    # What of the current period is paid for and not used up, in minor units:
    # by the days left, today included, or by what is left of what it includes, if that is less.
    def unused(record)
      row = record.row
      return 0 unless record.status == "ACTIVE" && row[:period_end] > @now

      charge = @db[CHARGES].where(subscription_id: row[:id], status: "PAID").reverse(:number).first or return 0
      given_back = Refunds.totals_by_order(@db, [charge[:order_id]]).fetch(charge[:order_id], 0)
      value = [charge[:amount] + charge[:credit] - given_back, 0].max
      (value * [days_left(row), Uses.new(@db, now: @now).share_left(row, record.plan)].min).floor
    end

    def days_left(row)
      days = ((row[:period_end] - row[:period_start]) / Periods::DAY).round
      Rational(((row[:period_end] - @now) / Periods::DAY).ceil.clamp(0, days), days)
    end

    def now(record, plan, due_today, risk)
      quote = quote(record, plan, unused(record))
      raise Refused, "offer_changed" unless quote && quote.due_today == due_today
      return move_free_days(record, plan, quote) if quote.free_until

      Bill.new(@db, now: @now).open_switch(record, plan, credit: quote.credit)
      Collect.new(@db).call(record, with_buyer: true, risk:)
    end

    def move_free_days(record, plan, quote)
      from = record.plan
      record.update(plan_id: plan[:id], next_plan_id: nil, period_end: quote.free_until, anchor_at: quote.free_until,
                    ends: false, stopped_by: nil, reminded_for: nil)
      Switch.tell(@db, record, from, "#{record.row[:id]}/#{@now.to_i}", trial: true)
      nil
    end

    def later(record, plan, due_today)
      raise Refused, "offer_changed" unless due_today.zero?
      return if record.row[:next_plan_id] == plan[:id]

      record.update(next_plan_id: plan[:id], ends: false, stopped_by: nil)
      News.event(@db, "updated", record)
      email = { from: record.plan[:name], at: record.row[:period_end] }
      News.email(@db, "switching", record, "#{record.row[:id]}/#{@now.to_i}", **email)
      nil
    end
  end
end
