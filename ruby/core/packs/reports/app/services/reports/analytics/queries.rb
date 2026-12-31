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
      # Every clock in the world is a whole number of quarter hours from UTC.
      ALIKE = "SELECT toStartOfFifteenMinutes(at) AS at, type, method, channel, location_id, #{SUMS} " \
              "FROM rows GROUP BY toStartOfFifteenMinutes(at), type, method, channel, location_id".freeze
      WEEK = "concat(toString(toDayOfWeek(#{DAY})), ' ', toString(#{HOUR}))".freeze

      KINDS = "SELECT 'kind' AS section, kind, tax_name, tax_ppm, refunded, sum(amount) AS amount, sum(tax) AS tax " \
              "FROM rows GROUP BY kind, tax_name, tax_ppm, refunded"
      # The same with the best selling items, from one read of the rows. What is alike is added up first, so that only
      # a few rows are counted twice.
      SALES = <<~SQL.freeze
        SELECT * EXCEPT place FROM (
          SELECT section, kind, tax_name, tax_ppm, refunded, name, detail, product_id, sum(quantity) AS quantity,
                 sum(amount) AS amount, sum(tax) AS tax, count() OVER (PARTITION BY section) AS of,
                 row_number() OVER (PARTITION BY section ORDER BY sum(amount) DESC, name, detail) AS place
            FROM (
              SELECT section, if(section = 'kind', kind, '') AS kind, if(section = 'kind', tax_name, '') AS tax_name,
                     if(section = 'kind', tax_ppm, 0) AS tax_ppm, section = 'kind' AND refunded AS refunded,
                     if(section = 'item', name, '') AS name, if(section = 'item', detail, '') AS detail,
                     if(section = 'item', nullIf(toString(product_id), '#{Reports::NOWHERE}'), NULL) AS product_id,
                     quantity, amount, tax
                FROM (
                  SELECT kind, tax_name, tax_ppm, refunded, name, detail, product_id, sum(quantity) AS quantity,
                         sum(amount) AS amount, sum(tax) AS tax
                    FROM rows GROUP BY kind, tax_name, tax_ppm, refunded, name, detail, product_id)
               ARRAY JOIN ['kind', 'item'] AS section
               WHERE section = 'kind' OR (NOT refunded AND kind NOT IN ('TIP', 'SHIPPING')))
           GROUP BY section, kind, tax_name, tax_ppm, refunded, name, detail, product_id)
         WHERE section = 'kind' OR place <= {item_limit:UInt32} ORDER BY section, place
      SQL

      MONEY = "SELECT %<day>s AS day, type, #{SUMS} FROM rows GROUP BY day, type".freeze
      SOLD = "SELECT %<day>s AS day, kind, tax_name, refunded, sum(amount) AS amount, sum(tax) AS tax " \
             "FROM rows GROUP BY day, kind, tax_name, refunded"
      OWED = "SELECT %<day>s AS day, sum(change) AS amount FROM rows WHERE purpose = 'prepaid' GROUP BY day"
      ENDS = "SELECT purpose, sumIf(change, #{DAY} < {first:Date}) AS opening, sum(change) AS closing " \
             "FROM rows GROUP BY purpose ORDER BY purpose".freeze

      module_function

      # From one read of the rows. Those of one hour that are alike are added up first, so that only a few
      # are counted once for each of these groupings.
      def sections(bucket, ways:)
        keys = { "time" => BUCKETS.fetch(bucket), **(ways ? { **WAYS, "week" => WEEK } : {}) }
        pairs = keys.map { |name, key| "('#{name}', #{key})" }.join(", ")
        "SELECT pair.1 AS section, pair.2 AS key, type, #{SUMS} FROM (#{ALIKE}) ARRAY JOIN [#{pairs}] AS pair " \
          "WHERE pair.1 != 'week' OR type = 'payment' GROUP BY section, key, type"
      end
    end
  end
end
