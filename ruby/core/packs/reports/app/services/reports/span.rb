# frozen_string_literal: true

module Reports
  # Some of a shop's days as rows of a report table: the stored rows of the days
  # and hours that are worked out, and the same sums made on the spot for the
  # rest. cut_at cuts the last day at a time, to compare half a day with half a day.
  class Span
    attr_reader :from, :to

    LIVE = { hours: Sums::HOURS, items: Sums::ITEMS, accounts: Sums::ACCOUNTS }.freeze
    # Today's balances are not kept by the hour, see Rollup.
    HOURLY = %i[hours items].freeze
    FILTERS = %i[currency channel location_id].freeze

    def initialize(db, merchant_id:, state:, from:, to:, cut_at: nil, **filters)
      @db = db
      @merchant_id = merchant_id
      @from = from
      @to = to
      @zone = state[:time_zone]
      @stored = [state[:built_through] || (from - 1), cut_at ? to - 1 : to].min
      @ends = cut_at
      @hours_to = state[:today_to] if !cut_at && @stored + 1 >= from && @stored < to && @stored == state[:built_through]
      @filters = filters.slice(*FILTERS).compact
    end

    # Asks for the report's rows. Call what it returns to get them, as [money by bucket and by way of
    # selling, what was sold]. ways and item_limit are left out for the days a report is compared with.
    def report(bucket:, ways: false, item_limit: nil)
      -> { read_report(bucket, ways, item_limit) }
    end

    # For the bookkeeper, by day or as one: see Journal.
    def money(by) = fetch(:hours, format(Queries::MONEY, day: day(by)))
    def sold(by) = fetch(:items, format(Queries::SOLD, day: day(by)))
    def owed(by) = fetch(:accounts, format(Queries::OWED, day: day(by)))

    # What each balance held before a day, and at the end of the span.
    def ends(first) = fetch(:accounts, Queries::ENDS, first:)

    private

    def read_report(bucket, ways, item_limit)
      fetch_both({ hours: Queries.sections(bucket, ways:), items: Queries.sold(item_limit) }, item_limit:)
    end

    def day(by) = by == "DAY" ? "day" : "'#{@to.iso8601}'::DATE"

    # Runs sql with rows standing for the span's rows of the table.
    def fetch(table, sql, **params)
      run("WITH rows AS MATERIALIZED (#{rows(table, LIVE)}) #{sql}", params, hours: HOURLY.include?(table))
    end

    # {hours: sql, items: sql}: both in one statement, so that today's events,
    # most of the work on a busy day, are gathered once.
    def fetch_both(queries, **params)
      events = Sums::EVENTS if live?
      tables = queries.map { |table, sql| "#{table} AS (WITH rows AS MATERIALIZED (#{rows(table, Sums::SHARED)}) #{sql})" }
      parts = queries.keys.map { "SELECT '#{it}' AS part, to_json(#{it}.*)::STRING AS row FROM #{it}" }
      rows = run("WITH #{[*events, *tables].join(', ')} #{parts.join(' UNION ALL ')}", params.compact)
      found = rows.group_by { it[:part].to_sym }
      queries.keys.map { |table| found.fetch(table, []).map { |one| JSON.parse(one[:row], symbolize_names: true) } }
    end

    def run(sql, params, hours: true)
      @db.fetch(sql, merchant_id: @merchant_id, zone: @zone, from: @from, stored: @stored,
                     **@filters, **times(hours), **params).all
    end

    def rows(table, live_sql)
      columns = Rollup::COLUMNS.fetch(table).join(", ")
      upto = @hours_to && HOURLY.include?(table) ? ":stored + 1" : ":stored"
      stored = "SELECT #{columns} FROM reports.#{table} WHERE merchant_id = :merchant_id AND day BETWEEN :from AND #{upto}"
      live = "SELECT #{columns} FROM (#{live_sql.fetch(table)}) WHERE true"
      parts = [(stored if @stored >= @from || @hours_to), (live if live?)].compact
      parts.map { "(#{it}#{filter(table)})" }.join(" UNION ALL ")
    end

    def filter(table)
      names = @filters.keys & Rollup::COLUMNS.fetch(table)
      names.map { " AND #{it} = :#{it}" }.join
    end

    def live? = @stored < @to

    # What is made on the spot: from starts to ends.
    def times(hours)
      return {} unless live?

      @starts ||= Rollup.starts(@db, [@from, @stored + 1].max, @zone)
      @ends ||= Rollup.starts(@db, @to + 1, @zone)
      { starts: (hours && @hours_to) || @starts, ends: @ends }
    end
  end
end
