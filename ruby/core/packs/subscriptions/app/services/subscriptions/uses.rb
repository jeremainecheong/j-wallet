# frozen_string_literal: true

require "securerandom"

module Subscriptions
  # What a plan includes ("1 coffee a day"), and having it. The buyer says so
  # on their phone at the counter, or the shop does it for them.
  class Uses
    # Free or paid for. Not while a payment is overdue: paying brings it back.
    USABLE = %w[TRIALING ACTIVE].freeze
    MOST = 100

    # The day begins at midnight where the shop is.
    DAYS_SQL = <<~SQL
      SELECT id, (date_trunc('day', :now::TIMESTAMPTZ AT TIME ZONE time_zone) AT TIME ZONE time_zone) AS from_,
             ((date_trunc('day', :now::TIMESTAMPTZ AT TIME ZONE time_zone) + INTERVAL '1 day') AT TIME ZONE time_zone) AS until_
        FROM onboarding.merchants WHERE id IN :ids
    SQL

    def initialize(db, now:)
      @db = db
      @now = now
    end

    # Once per idempotency key. Returns the use.
    def use(id, by:, actor:, key:)
      done = Jwallet::Shared::Db.transaction(@db) do
        Idempotency.run(@db, actor:, operation: "subscriptions.use", key:, params: { id: }) do
          # Two phones at once: the second waits here, and finds it used.
          row = @db[TABLE].where(id:).for_update.first
          window = usable!(row)
          use_id = SecureRandom.uuid
          @db[USES].insert(id: use_id, subscription_id: id, merchant_id: row[:merchant_id], counts_from: window[:from],
                           used_at: @now, used_by: by)
          { "id" => use_id }
        end
      end
      @db[USES].where(id: done.fetch("id")).first
    end

    # The shop takes one back, and the buyer can use it again. Repeating it changes nothing.
    def undo(id, merchant_id:)
      uses = @db[USES].where(id:, merchant_id:) if Jwallet::Shared::Ids.uuid?(id)
      raise NotFound, "use #{id} not found" if uses.nil? || uses.empty?

      uses.where(undone_at: nil).update(undone_at: @now)
      uses.first
    end

    # Subscription id => what is left of what its plan includes, and when there
    # is more. Those whose plan includes nothing are left out.
    def left(rows, plans)
      rows = rows.select { plans.fetch(it[:plan_id])[:includes] }
      return {} if rows.empty?

      days = days(rows.map { it[:merchant_id] })
      windows = rows.to_h { [it[:id], window(it, plans.fetch(it[:plan_id]), days)] }
      used = @db[USES].where(%i[subscription_id counts_from] => windows.map { |id, window| [id, window[:from]] }, undone_at: nil)
                      .group_and_count(:subscription_id).as_hash(:subscription_id, :count)
      rows.to_h { [it[:id], standing(it, plans.fetch(it[:plan_id]), windows[it[:id]], used.fetch(it[:id], 0))] }
    end

    # How much of what a plan includes per period is still there, from 0 to 1. What comes
    # every day is not saved up, so for that only the days count.
    def share_left(row, plan)
      return 1 unless plan[:includes] && plan[:includes_every] == "PERIOD"

      used = @db[USES].where(subscription_id: row[:id], counts_from: row[:period_start], undone_at: nil).count
      Rational([plan[:includes_count] - used, 0].max, plan[:includes_count])
    end

    # Newest first: one subscription's, or everything handed over at the shop today.
    def of(subscription_id, limit: 30) = @db[USES].where(subscription_id:).reverse(:used_at, :id).limit(limit).all

    def today(merchant_id)
      from = days([merchant_id]).fetch(merchant_id)[:from]
      @db[USES].where(merchant_id:).where { used_at >= from }.reverse(:used_at, :id).limit(MOST).all
    end

    private

    def usable!(row)
      plan = @db[PLANS].where(id: row[:plan_id]).first
      raise Refused, "nothing_included" unless plan[:includes]
      raise Refused, "payment_due" if row[:status] == "PAST_DUE"
      raise Refused, "not_now" unless USABLE.include?(row[:status])

      window = window(row, plan, days([row[:merchant_id]]))
      used = @db[USES].where(subscription_id: row[:id], counts_from: window[:from], undone_at: nil).count
      raise Refused, "used_up" if used >= plan[:includes_count]

      window
    end

    # When there is more: tomorrow or next period, unless it is over by then.
    def standing(row, plan, window, used)
      stops = row[:ends] || row[:pauses] || row[:next_plan_id]
      more_at = window[:until] unless stops && window[:until] >= row[:period_end]
      usable = USABLE.include?(row[:status])
      { left: usable ? [plan[:includes_count] - used, 0].max : 0, more_at: usable ? more_at : nil }
    end

    def window(row, plan, days)
      return days.fetch(row[:merchant_id]) if plan[:includes_every] == "DAY"

      { from: row[:period_start], until: row[:period_end] }
    end

    def days(merchant_ids)
      @db.fetch(DAYS_SQL, now: @now, ids: merchant_ids.uniq).to_h { [it[:id], { from: it[:from_], until: it[:until_] }] }
    end
  end
end
