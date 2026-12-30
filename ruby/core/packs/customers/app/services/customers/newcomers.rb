# frozen_string_literal: true

module Customers
  # Do first-time customers come back? "Back" is another visit on a later day
  # (the shop's calendar) within BACK_DAYS of the first, so a second coffee
  # an hour later is not counted, and everybody gets the same time to return.
  class Newcomers
    BACK_DAYS = 30
    # The figure is about first visits in this many days, up to BACK_DAYS ago.
    WINDOW = 90
    MONTHS = 6

    # One row per month of the first visit and age: "recent" and "before" are the two windows of the figure.
    # Each newcomer's own visits are looked up. Left to choose, the database reads every visit the shop ever had.
    SQL = <<~SQL.freeze
      WITH firsts AS (
        SELECT c.buyer_id, (c.first_visit_at AT TIME ZONE :zone)::DATE AS first_day,
               CASE WHEN c.first_visit_at >= now() - INTERVAL '#{BACK_DAYS} days' THEN 'new'
                    WHEN c.first_visit_at >= now() - INTERVAL '#{BACK_DAYS + WINDOW} days' THEN 'recent'
                    WHEN c.first_visit_at >= now() - INTERVAL '#{BACK_DAYS + (2 * WINDOW)} days' THEN 'before'
                    ELSE 'old' END AS age
          FROM customers.customers c
         WHERE c.merchant_id = :merchant_id AND c.visits > 0 AND c.first_visit_at >= :since
      ), later AS (
        SELECT DISTINCT c.buyer_id
          FROM customers.customers c
          INNER LOOKUP JOIN customers.visits@visits_by_customer v
                 ON v.merchant_id = c.merchant_id AND v.buyer_id = c.buyer_id
                AND v.at >= (date_trunc('day', c.first_visit_at AT TIME ZONE :zone) + INTERVAL '1 day') AT TIME ZONE :zone
                AND v.at <= c.first_visit_at + INTERVAL '#{BACK_DAYS} days'
         WHERE c.merchant_id = :merchant_id AND c.visits > 0 AND c.first_visit_at >= :since AND v.kept
      )
      SELECT date_trunc('month', f.first_day)::DATE AS starts_on, f.age, count(*) AS people, count(later.buyer_id) AS back
        FROM firsts f LEFT JOIN later ON later.buyer_id = f.buyer_id
       GROUP BY 1, 2
    SQL

    def initialize(db, merchant)
      @db = db
      @merchant_id = merchant[:id]
      @zone = merchant[:time_zone]
    end

    # {people:, back:, people_before:, back_before:, months: [{starts_on:, people:, back:, settled:}],
    #  reminder_after_days:}: the last WINDOW days that can be judged, the
    # WINDOW before them, and each month, oldest first. A month is settled once
    # everybody in it had their BACK_DAYS.
    def call
      today = TZInfo::Timezone.get(@zone).now.to_date
      starts = Array.new(MONTHS) { Date.new(today.year, today.month) << (MONTHS - 1 - it) }
      # A day early, so that every time zone's first of the month is in.
      since = [starts.first - 1, today - (BACK_DAYS + (2 * WINDOW)) - 1].min
      rows = @db.fetch(SQL, merchant_id: @merchant_id, zone: @zone, since:).all
      recent, before = %w[recent before].map { |age| total(rows.select { it[:age] == age }) }
      { **recent, people_before: before[:people], back_before: before[:back], reminder_after_days:,
                  months: starts.map { |starts_on| month(starts_on, rows.select { it[:starts_on] == starts_on }, today) } }
    end

    def reminder_after_days
      @db[CAMPAIGNS].where(merchant_id: @merchant_id, audience: "FIRST", status: "ON").get(:after_days)
    end

    private

    def total(rows) = { people: rows.sum { it[:people] }, back: rows.sum { it[:back] } }

    def month(starts_on, rows, today)
      settled = (starts_on >> 1) + BACK_DAYS <= today
      { starts_on:, **total(rows), settled: }
    end
  end
end
