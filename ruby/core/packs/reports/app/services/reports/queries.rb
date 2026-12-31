# frozen_string_literal: true

module Reports
  # What a report asks of a span's rows, for CockroachDB. Analytics::Queries asks ClickHouse the same.
  module Queries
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

    MONEY = "SELECT %<day>s AS day, type, #{SUMS} FROM rows GROUP BY 1, 2".freeze
    SOLD = "SELECT %<day>s AS day, kind, tax_name, refunded, sum(amount)::INT8 AS amount, sum(tax)::INT8 AS tax " \
           "FROM rows GROUP BY 1, 2, 3, 4"

    # What the shop owes on gift cards and deals it sold.
    OWED = "SELECT %<day>s AS day, sum(change)::INT8 AS amount FROM rows WHERE purpose = 'prepaid' GROUP BY 1"

    ENDS = <<~SQL
      SELECT purpose, COALESCE(sum(change) FILTER (WHERE day < :first), 0)::INT8 AS opening, sum(change)::INT8 AS closing
        FROM rows GROUP BY 1 ORDER BY 1
    SQL

    module_function

    # Every way the rows are added up, in one read of them.
    def sections(bucket, ways:)
      sql = { "time" => BUCKETS.fetch(bucket), **(ways ? WAYS : {}) }.map do |name, key|
        "SELECT '#{name}' AS section, #{key} AS key, type, #{SUMS} FROM rows GROUP BY 2, 3"
      end
      sql << WEEK if ways
      sql.join(" UNION ALL ")
    end

    def sold(item_limit) = item_limit ? "#{KINDS} UNION ALL (#{ITEMS})" : KINDS
  end
end
