# frozen_string_literal: true

module Spending
  # Adds up what one wallet's owner paid shops.
  class Totals
    # Purchases of the wallet and of its owner's saved cards since a moment,
    # each from an index on who paid and when.
    PURCHASES = <<~SQL
      SELECT p.id, p.order_id, p.created_at, p.amount - p.reward_amount AS amount
        FROM payments.payments AS p
       WHERE p.wallet_id = :wallet_id AND p.method = 'WALLET' AND p.created_at >= :since
      UNION ALL
      SELECT p.id, p.order_id, a.created_at, p.amount - p.reward_amount
        FROM payments.payment_attempts AS a
        INNER LOOKUP JOIN payments.payments AS p ON p.payment_attempt_id = a.id
               AND p.payment_attempt_id IS NOT NULL AND p.method = 'CARD'
       WHERE a.buyer_id = :owner_id AND a.kind = 'ORDER' AND a.currency = :currency AND a.created_at >= :since
    SQL

    BACK = <<~SQL
      SELECT payment_id, sum(amount - reward_amount) AS amount FROM payments.refunds
       WHERE payment_id IN (SELECT id FROM bought) AND status <> 'FAILED' GROUP BY payment_id
    SQL

    BY_SHOP = <<~SQL.freeze
      WITH bought AS (#{PURCHASES}), back AS (#{BACK})
      SELECT to_char(b.created_at AT TIME ZONE :time_zone, 'YYYY-MM') AS month, o.merchant_id, m.name AS merchant_name,
             sum(b.amount - COALESCE(back.amount, 0))::INT8 AS amount, count(DISTINCT b.order_id) AS purchases
        FROM bought AS b
        INNER LOOKUP JOIN orders.orders AS o ON o.id = b.order_id
        INNER LOOKUP JOIN onboarding.merchants AS m ON m.id = o.merchant_id
        LEFT JOIN back ON back.payment_id = b.id
       GROUP BY 1, 2, 3
      HAVING sum(b.amount - COALESCE(back.amount, 0)) > 0
       ORDER BY 1, 4 DESC, 3
    SQL

    def initialize(db, wallet)
      @db = db
      @wallet = wallet
    end

    # {month:, merchant_id:, merchant_name:, amount:, purchases:} from a day on there, most spent first in each month.
    def since(day, time_zone)
      since = @db.get(Sequel.lit("(?::DATE)::TIMESTAMP AT TIME ZONE ?", day.iso8601, time_zone))
      @db.fetch(BY_SHOP, wallet_id: @wallet[:id], owner_id: @wallet[:owner_id], currency: @wallet[:currency], since:,
                         time_zone:).all
    end
  end
end
