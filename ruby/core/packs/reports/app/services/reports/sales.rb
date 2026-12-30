# frozen_string_literal: true

module Reports
  # The sales report: what came in, what it cost and what is left, over some
  # days, next to the same for the days it is compared with.
  class Sales
    SUMS = "sum(orders)::INT8 AS orders, sum(gross)::INT8 AS gross, sum(fee)::INT8 AS fee, sum(reward)::INT8 AS reward, " \
           "sum(prepaid)::INT8 AS prepaid, sum(net)::INT8 AS net"
    BUCKETS = { "HOUR" => "lpad(hour::STRING, 2, '0')", "DAY" => "day::STRING", "WEEK" => "date_trunc('week', day)::DATE::STRING",
                "MONTH" => "date_trunc('month', day)::DATE::STRING" }.freeze
    # Monday is 1.
    WEEK = "SELECT 'week', extract(ISODOW FROM day)::INT4::STRING || ' ' || hour::STRING, type, #{SUMS} " \
           "FROM rows WHERE type = 'payment' GROUP BY 2, 3".freeze

    WAYS = { "method" => "method", "channel" => "channel", "location" => "location_id::STRING" }.freeze

    KINDS = "SELECT 'kind' AS section, kind, tax_name, tax_ppm, refunded, NULL::STRING AS name, NULL::STRING AS detail, " \
            "NULL::UUID AS product_id, NULL::INT8 AS quantity, sum(amount)::INT8 AS amount, sum(tax)::INT8 AS tax, " \
            "NULL::INT8 AS of FROM rows GROUP BY 2, 3, 4, 5"
    ITEMS = <<~SQL
      SELECT 'item', NULL, NULL, NULL, NULL, name, detail, product_id, sum(quantity)::INT8, sum(amount)::INT8, sum(tax)::INT8,
             count(*) OVER ()
        FROM rows WHERE NOT refunded AND kind NOT IN ('TIP', 'SHIPPING') GROUP BY name, detail, product_id
       ORDER BY sum(amount) DESC, name, detail LIMIT :item_limit
    SQL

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
    def initialize(span, before, item_limit:)
      @item_limit = item_limit
      @span = span
      @before = before
      @bucket = Sales.bucket(span.from, span.to)
    end

    def call
      hours, sold = @span.fetch_both({ hours: sections(WAYS), items: "#{KINDS} UNION ALL (#{ITEMS})" },
                                     item_limit: @item_limit)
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

      hours, kinds = @before.fetch_both({ hours: sections, items: KINDS })
      found = grouped(hours)
      { totals_before: Figures.of(found[:time]), times_before: series(@before, found),
        parts_before: Figures.parts(kinds) }
    end

    # Every way the rows are added up, in one read of them.
    def sections(groups = {})
      sql = { "time" => BUCKETS.fetch(@bucket), **groups }.map do |name, key|
        "SELECT '#{name}' AS section, #{key} AS key, type, #{SUMS} FROM rows GROUP BY 2, 3"
      end
      sql << WEEK unless groups.empty?
      sql.join(" UNION ALL ")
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
