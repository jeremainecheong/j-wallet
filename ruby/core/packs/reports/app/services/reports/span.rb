# frozen_string_literal: true

module Reports
  # Some of a shop's days as rows of a report table: the stored rows of the days
  # that are worked out, and the same sums made on the spot for the rest. until
  # cuts the last day at a time, to compare half a day with half a day.
  class Span
    attr_reader :from, :to

    LIVE = { hours: Sums::HOURS, items: Sums::ITEMS, accounts: Sums::ACCOUNTS }.freeze
    FILTERS = %i[currency channel location_id].freeze

    def initialize(db, merchant_id:, state:, from:, to:, cut_at: nil, **filters)
      @db = db
      @merchant_id = merchant_id
      @from = from
      @to = to
      @zone = state[:time_zone]
      @stored = [state[:built_through] || (from - 1), cut_at ? to - 1 : to].min
      @ends = cut_at
      @filters = filters.slice(*FILTERS).compact
    end

    # Runs sql with rows standing for the span's rows of the table.
    def fetch(table, sql, **params)
      @db.fetch("WITH rows AS MATERIALIZED (#{rows(table)}) #{sql}",
                merchant_id: @merchant_id, zone: @zone, from: @from, stored: @stored, **@filters, **times, **params).all
    end

    private

    def rows(table)
      columns = Rollup::COLUMNS.fetch(table).join(", ")
      stored = "SELECT #{columns} FROM reports.#{table} WHERE merchant_id = :merchant_id AND day BETWEEN :from AND :stored"
      live = "SELECT #{columns} FROM (#{LIVE.fetch(table)}) WHERE true"
      parts = [(stored if @stored >= @from), (live if live?)].compact
      parts.map { "(#{it}#{filter(table)})" }.join(" UNION ALL ")
    end

    def filter(table)
      names = @filters.keys & Rollup::COLUMNS.fetch(table)
      names.map { " AND #{it} = :#{it}" }.join
    end

    def live? = @stored < @to

    def times
      return {} unless live?

      first = [@from, @stored + 1].max
      @times ||= { starts: Rollup.starts(@db, first, @zone), ends: @ends || Rollup.starts(@db, @to + 1, @zone) }
    end
  end
end
