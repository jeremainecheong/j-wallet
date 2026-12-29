# frozen_string_literal: true

require "date"

module Subscriptions
  # How subscriptions are doing at a shop.
  class Results
    WEEKS = 12
    DAYS = 30

    # What is coming in counts those who pay: not trials, pauses or people on their way out.
    PEOPLE_SQL = <<~SQL
      SELECT s.plan_id, s.status, s.ends, count(*) AS people
        FROM subscriptions.subscriptions AS s
       WHERE s.merchant_id = :merchant_id AND s.status IN ('TRIALING', 'ACTIVE', 'PAST_DUE', 'PAUSED')
       GROUP BY 1, 2, 3
    SQL

    CHANGE_SQL = <<~SQL
      SELECT count(*) FILTER (WHERE created_at > :since) AS joined, count(*) FILTER (WHERE canceled_at > :since) AS left_
        FROM subscriptions.subscriptions
       WHERE merchant_id = :merchant_id AND status != 'JOINING' AND cancel_reason IS DISTINCT FROM 'first_payment_failed'
    SQL

    # Recovered: paid after a first refusal.
    TAKEN_SQL = <<~SQL
      SELECT COALESCE(sum(amount), 0)::INT8 AS taken, COALESCE(sum(amount) FILTER (WHERE tries > 1), 0)::INT8 AS recovered
        FROM subscriptions.charges WHERE merchant_id = :merchant_id AND status = 'PAID' AND paid_at > :since
    SQL

    USED_SQL = <<~SQL
      SELECT count(*) AS used FROM subscriptions.uses
       WHERE merchant_id = :merchant_id AND used_at > :since AND undone_at IS NULL
    SQL

    WEEKS_SQL = <<~SQL
      SELECT date_trunc('week', paid_at AT TIME ZONE 'UTC')::DATE AS starts_on, sum(amount)::INT8 AS taken, count(*) AS payments
        FROM subscriptions.charges WHERE merchant_id = :merchant_id AND status = 'PAID' AND paid_at >= :since
       GROUP BY 1
    SQL

    def initialize(db, merchant_id, now:)
      @db = db
      @merchant_id = Merchants.find!(db, merchant_id)[:id]
      @now = now
    end

    def call
      since = @now - (DAYS * Periods::DAY)
      plans = @db[PLANS].where(merchant_id: @merchant_id).as_hash(:id)
      people = @db.fetch(PEOPLE_SQL, merchant_id: @merchant_id).all
      changed = @db.fetch(CHANGE_SQL, merchant_id: @merchant_id, since:).first
      { currency: plans.values.first&.fetch(:currency) || "USD", monthly: monthly(people, plans), **counts(people),
        joined: changed[:joined], left: changed[:left_], **@db.fetch(TAKEN_SQL, merchant_id: @merchant_id, since:).first,
        **@db.fetch(USED_SQL, merchant_id: @merchant_id, since:).first, weeks: }
    end

    private

    def monthly(people, plans)
      paying = people.select { %w[ACTIVE PAST_DUE].include?(it[:status]) && !it[:ends] }
      paying.sum { it[:people] * Periods.monthly(plans.fetch(it[:plan_id])) }
    end

    def counts(people)
      by_status = people.group_by { it[:status] }.transform_values { |rows| rows.sum { it[:people] } }
      %w[ACTIVE TRIALING PAST_DUE PAUSED].to_h { |status| [status.downcase.to_sym, by_status.fetch(status, 0)] }
    end

    def weeks
      today = @now.utc.to_date
      first = today - (today.cwday - 1) - (7 * (WEEKS - 1))
      found = @db.fetch(WEEKS_SQL, merchant_id: @merchant_id,
                                   since: Time.utc(first.year, first.month, first.day)).as_hash(:starts_on)
      Array.new(WEEKS) do |i|
        starts_on = first + (7 * i)
        found.fetch(starts_on, { taken: 0, payments: 0 }).merge(starts_on:)
      end
    end
  end
end
