# frozen_string_literal: true

module Reports
  # The sales report: what came in, what it cost and what is left, over some
  # days, next to the same for the days it is compared with.
  class Sales
    # What one bar of a chart is.
    def self.bucket(from, to)
      case (to - from).to_i + 1
      when 1 then "HOUR"
      when 2..92 then "DAY"
      when 93..200 then "WEEK"
      else "MONTH"
      end
    end

    # before is nil when nothing is compared.
    def initialize(span, before = nil, item_limit:)
      @item_limit = item_limit
      @span = span
      @before = before
      @bucket = Sales.bucket(span.from, span.to)
    end

    def call
      asked = @span.report(bucket: @bucket, ways: true, item_limit: @item_limit)
      @asked_before = @before&.report(bucket: @bucket)
      hours, sold = asked.call
      found = grouped(hours)
      kinds, items = sold.group_by { it[:section] }.values_at("kind", "item").map(&:to_a)
      {
        bucket: @bucket, totals: Figures.of(found[:time]), parts: Figures.parts(kinds), times: series(@span, found),
        methods: Figures.by_key(paid(found[:method])), channels: Figures.by_key(paid(found[:channel])),
        locations: Figures.by_key(paid(found[:location])), week: Figures.by_key(found[:week]),
        items: items.map { |item| item.slice(:name, :detail, :product_id, :quantity, :amount, :tax) },
        item_count: items.first&.fetch(:of).to_i, taxes: Figures.taxes(kinds), **before
      }
    end

    private

    def before
      return {} unless @before

      hours, kinds = @asked_before.call
      found = grouped(hours)
      { totals_before: Figures.of(found[:time]), times_before: series(@before, found),
        parts_before: Figures.parts(kinds) }
    end

    def grouped(rows) = Hash.new { [] }.update(rows.group_by { it[:section].to_sym })

    # What is not about an order has no way it was paid, channel or place.
    def paid(rows) = rows.reject { %w[payout other].include?(it[:type]) }

    def series(span, found)
      Figures.series(found[:time], keys(span.from, span.to))
    end

    def keys(from, to)
      case @bucket
      when "HOUR" then Array.new(24) { format("%02d", it) }
      when "DAY" then (from..to).map(&:iso8601)
      when "WEEK" then (from..to).map { it - it.cwday + 1 }.uniq.map(&:iso8601)
      else (from..to).map { it - it.mday + 1 }.uniq.map(&:iso8601)
      end
    end
  end
end
