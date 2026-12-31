# frozen_string_literal: true

module Reports
  module Analytics
    # Some of a shop's days, from ClickHouse. Answers what Reports::Span does, with the same rows.
    class Span
      attr_reader :from, :to

      # starts, ends: the first moment of from, and the first one after to.
      def initialize(snapshot, zone:, from:, to:, starts:, ends:, **filters)
        @snapshot = snapshot
        @zone = zone
        @from = from
        @to = to
        @times = { starts:, ends: }
        @filters = filters.slice(*Reports::Span::FILTERS).compact
      end

      # Everything a report asks is asked at the same moment, side by side. ClickHouse has the processors for it.
      def report(bucket:, ways: false, item_limit: nil)
        @snapshot.latest
        asked = [aside { rows(:events, Queries.sections(bucket, ways:)) },
                 aside { item_limit ? rows(:items, Queries::SALES, item_limit:) : rows(:items, Queries::KINDS) }]
        -> { asked.map(&:value) }
      end

      def money(by) = dated(:events, Queries::MONEY, by)
      def sold(by) = dated(:items, Queries::SOLD, by)
      def owed(by) = dated(:changes, Queries::OWED, by)

      def ends(first) = rows(:changes, Queries::ENDS, first: first.iso8601)

      private

      def aside
        Thread.new do
          Thread.current.report_on_exception = false # whoever waits for the value hears of it
          yield
        end
      end

      def dated(table, sql, by)
        rows(table, format(sql, day: by == "DAY" ? Queries::DAY : "'#{@to.iso8601}'"))
          .map { |row| row.merge(day: Date.iso8601(row[:day])) }
      end

      def rows(table, sql, **)
        # Balances belong to a shop, not to a till or a way of selling.
        filters = table == :changes ? @filters.slice(:currency) : @filters
        @snapshot.rows(table, sql, filters:, zone: @zone, **@times, **)
      end
    end
  end
end
