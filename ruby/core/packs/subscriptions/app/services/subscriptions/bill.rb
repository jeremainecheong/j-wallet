# frozen_string_literal: true

module Subscriptions
  # Opens the charge for a period: an order, and when to try it again.
  class Bill
    DAY = Periods::DAY

    def initialize(db, now:)
      @db = db
      @now = now
    end

    # number is the period to pay for. restart: the period begins now.
    def open(record, number:, restart: false)
      bounds = bounds_of(record, number)
      if restart || bounds[1] <= @now
        # Nobody pays for a time that has passed, or while paused.
        record.update(anchor_at: @now, anchor_number: number, due_at: @now)
        bounds = bounds_of(record, number)
      end
      gaps = Periods.retry_gaps(record.plan)
      record.open_charge(number:, bounds:, order_for: ->(id) { order(record, id) }, tries: 1,
                         next_try_at: @now + (gaps.first * DAY), retry_until: @now + (gaps.sum * DAY))
    end

    # The period after the last one paid for.
    def next_number(record)
      last = @db[CHARGES].where(subscription_id: record.row[:id], status: "PAID").max(:number)
      last ? last + 1 : record.row[:anchor_number]
    end

    # Counts another try of the charge that is open.
    def try_again(record)
      charge = record.charge
      gaps = Periods.retry_gaps(record.plan)
      following = @now + ((gaps[charge[:tries]] || gaps.last) * DAY)
      record.update_charge(tries: charge[:tries] + 1,
                           next_try_at: @now >= charge[:retry_until] ? nil : [following, charge[:retry_until]].min)
    end

    private

    def bounds_of(record, number) = Periods.bounds(record.plan, **record.row.slice(:anchor_at, :anchor_number), number:)

    def order(record, charge_id)
      plan = record.plan
      Orders.create_within(@db, merchant_id: plan[:merchant_id], intent: "CAPTURE", merchant_reference: plan[:name],
                                amount: Jwallet::Shared::Money.new(amount_minor: plan[:amount], currency: plan[:currency]),
                                subscription_charge_id: charge_id)
    end
  end
end
