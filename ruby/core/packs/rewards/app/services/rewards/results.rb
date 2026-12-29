# frozen_string_literal: true

require "date"

module Rewards
  # What rewards cost a shop next to what its customers spent. Counts every
  # way of paying since rewards began, refunds and disputes taken off. A visit
  # nobody has claimed is not in it: we don't know who came.
  class Results
    WEEKS = 12
    DAYS = 30

    PEOPLE_SQL = <<~SQL
      SELECT count(*) AS members, count(*) FILTER (WHERE visits > 1) AS returning_members,
             COALESCE(sum(GREATEST(credit, 0)), 0)::INT8 AS outstanding
        FROM rewards.members WHERE merchant_id = :merchant_id AND currency = :currency AND visits > 0
    SQL

    SALES_SQL = <<~SQL
      SELECT count(*) AS visits, COALESCE(sum(paid - refunded - disputed), 0)::INT8 AS sales,
             COALESCE(sum(paid - refunded - disputed) FILTER (WHERE number > 1), 0)::INT8 AS repeat_sales,
             COALESCE(sum(used - restored), 0)::INT8 AS cost, COALESCE(sum(fee_saved), 0)::INT8 AS fees_saved
        FROM rewards.visits
       WHERE merchant_id = :merchant_id AND created_at > now() - :days * '1 day'::INTERVAL AND member_id IS NOT NULL
    SQL

    UNCLAIMED_SQL = <<~SQL
      SELECT count(*) AS unclaimed FROM rewards.visits
       WHERE merchant_id = :merchant_id AND created_at > now() - :days * '1 day'::INTERVAL AND member_id IS NULL
    SQL

    WEEKS_SQL = <<~SQL
      SELECT date_trunc('week', created_at AT TIME ZONE 'UTC')::DATE AS starts_on,
             COALESCE(sum(paid - refunded - disputed) FILTER (WHERE number > 1), 0)::INT8 AS repeat_sales,
             sum(used - restored)::INT8 AS cost
        FROM rewards.visits WHERE merchant_id = :merchant_id AND created_at >= :since AND member_id IS NOT NULL
       GROUP BY 1
    SQL

    def initialize(db, merchant_id)
      @db = db
      @merchant = Merchants.find!(db, merchant_id)
    end

    def call
      program = Programs.active(@db, @merchant)
      currency = (program || last_program)&.fetch(:currency) || "USD"
      merchant_id = @merchant[:id]
      { program:, currency:, **@db.fetch(PEOPLE_SQL, merchant_id:, currency:).first,
        **@db.fetch(SALES_SQL, merchant_id:, days: DAYS).first,
        **@db.fetch(UNCLAIMED_SQL, merchant_id:, days: DAYS).first, weeks: weeks(merchant_id) }
    end

    private

    def last_program = @db[PROGRAMS].where(merchant_id: @merchant[:id]).reverse(:created_at).first

    def weeks(merchant_id)
      today = Time.now.utc.to_date
      first = today - (today.cwday - 1) - (7 * (WEEKS - 1))
      found = @db.fetch(WEEKS_SQL, merchant_id:, since: Time.utc(first.year, first.month, first.day)).as_hash(:starts_on)
      Array.new(WEEKS) do |i|
        starts_on = first + (7 * i)
        found.fetch(starts_on, { repeat_sales: 0, cost: 0 }).merge(starts_on:)
      end
    end
  end
end
