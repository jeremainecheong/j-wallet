# frozen_string_literal: true

module Reports
  module Analytics
    # What Reports::Queries asks, in ClickHouse's SQL. Days and hours are worked out here from the
    # time of each row, by the shop's clock.
    module Queries
      SUMS = "sum(orders) AS orders, sum(gross) AS gross, sum(fee) AS fee, sum(reward) AS reward, " \
             "sum(prepaid) AS prepaid, sum(net) AS net"
      DAY = "toDate(at, {zone:String})"
      HOUR = "toHour(at, {zone:String})"
      BUCKETS = { "HOUR" => "leftPad(toString(#{HOUR}), 2, '0')", "DAY" => "toString(#{DAY})",
                  "WEEK" => "toString(toMonday(#{DAY}))", "MONTH" => "toString(toStartOfMonth(#{DAY}))" }.freeze
      WAYS = { "method" => "toString(method)", "channel" => "toString(channel)", "location" => "toString(location_id)" }.freeze
      WEEK = "concat(toString(toDayOfWeek(#{DAY})), ' ', toString(#{HOUR}))".freeze

      KINDS = "SELECT 'kind' AS section, kind, tax_name, tax_ppm, refunded, sum(amount) AS amount, sum(tax) AS tax " \
              "FROM rows GROUP BY kind, tax_name, tax_ppm, refunded"
      ITEMS = <<~SQL.freeze
        SELECT 'item' AS section, name, detail, nullIf(toString(product_id), '#{Reports::NOWHERE}') AS product_id,
               sum(quantity) AS quantity, sum(amount) AS amount, sum(tax) AS tax, count() OVER () AS of
          FROM rows WHERE NOT refunded AND kind NOT IN ('TIP', 'SHIPPING') GROUP BY name, detail, product_id
         ORDER BY sum(amount) DESC, name, detail LIMIT {item_limit:UInt32}
      SQL

      MONEY = "SELECT %<day>s AS day, type, #{SUMS} FROM rows GROUP BY day, type".freeze
      SOLD = "SELECT %<day>s AS day, kind, tax_name, refunded, sum(amount) AS amount, sum(tax) AS tax " \
             "FROM rows GROUP BY day, kind, tax_name, refunded"
      OWED = "SELECT %<day>s AS day, sum(change) AS amount FROM rows WHERE purpose = 'prepaid' GROUP BY day"
      ENDS = "SELECT purpose, sumIf(change, #{DAY} < {first:Date}) AS opening, sum(change) AS closing " \
             "FROM rows GROUP BY purpose ORDER BY purpose".freeze

      module_function

      # All in one pass: every row counts once in each of these groupings.
      def sections(bucket, ways:)
        keys = { "time" => BUCKETS.fetch(bucket), **(ways ? { **WAYS, "week" => WEEK } : {}) }
        pairs = keys.map { |name, key| "('#{name}', #{key})" }.join(", ")
        "SELECT pair.1 AS section, pair.2 AS key, type, #{SUMS} FROM rows ARRAY JOIN [#{pairs}] AS pair " \
          "WHERE pair.1 != 'week' OR type = 'payment' GROUP BY section, key, type"
      end
    end
  end
end
