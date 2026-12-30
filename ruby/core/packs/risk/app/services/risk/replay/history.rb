# frozen_string_literal: true

module Risk
  class Replay
    # Everything people did, oldest first, as the checks would have met it.
    # Read from what core keeps anyway, so it also works for the time before
    # there were any checks.
    class History
      # row: an attempt's own facts. outcome: DECLINED, or nil. disputed_at:
      # when the card's owner said it was not them.
      Event = Data.define(:row, :reference_id, :outcome, :disputed_at) do
        def at = row[:at]
      end

      SOURCES = {
        "card_payment" => <<~SQL,
          SELECT a.id AS reference_id, o.amount, o.currency, COALESCE(a.buyer_id, f.buyer_id) AS buyer_id, o.merchant_id,
                 NULL::UUID AS counterparty_id, o.id AS order_id, a.stripe_payment_method_id AS card_key,
                 CASE WHEN a.status IN ('DECLINED', 'FAILED') THEN 'DECLINED' END AS outcome,
                 (SELECT min(d.opened_at) FROM payments.payments AS p JOIN cases.disputes AS d ON d.payment_id = p.id
                   WHERE p.payment_attempt_id = a.id AND p.payment_attempt_id IS NOT NULL AND d.reason = 'fraudulent') AS disputed_at, a.created_at AS at,
                 (SELECT s.id FROM orders.till_sales AS s WHERE s.order_id = o.id) AS sale_id
            FROM payments.payment_attempts AS a JOIN orders.orders AS o ON o.id = a.order_id
                 LEFT JOIN orders.funding_plans AS f ON f.id = a.funding_plan_id
           WHERE a.kind = 'ORDER'
        SQL
        "wallet_payment" => <<~SQL,
          SELECT p.id, o.amount, o.currency, w.owner_id, o.merchant_id, NULL, o.id, NULL, NULL, NULL, p.created_at, NULL
            FROM payments.payments AS p JOIN orders.orders AS o ON o.id = p.order_id JOIN wallet.wallets AS w ON w.id = p.wallet_id
                 LEFT JOIN orders.funding_plans AS f ON f.id = p.funding_plan_id
           WHERE p.method = 'WALLET' AND COALESCE(f.card_amount, 0) = 0
        SQL
        "top_up" => <<~SQL,
          SELECT t.id, t.amount, t.currency, w.owner_id, NULL, NULL, NULL,
                 CASE WHEN a.method = 'CARD' THEN a.stripe_payment_method_id END,
                 CASE WHEN a.method = 'CARD' AND a.status IN ('DECLINED', 'FAILED') THEN 'DECLINED' END, NULL, t.created_at, NULL
            FROM wallet.topups AS t JOIN wallet.wallets AS w ON w.id = t.wallet_id
                 LEFT JOIN payments.payment_attempts AS a ON a.id = t.payment_attempt_id
        SQL
        "transfer" => <<~SQL,
          SELECT t.id, t.amount, t.currency, f.owner_id, NULL, r.owner_id, NULL, NULL, NULL, NULL, t.created_at, NULL
            FROM wallet.transfers AS t JOIN wallet.wallets AS f ON f.id = t.from_wallet_id
                 JOIN wallet.wallets AS r ON r.id = t.to_wallet_id
        SQL
        "payout" => <<~SQL
          SELECT p.id, p.amount, p.currency, NULL, p.merchant_id, NULL, NULL, NULL, NULL, NULL, p.created_at, NULL
            FROM funds.payouts AS p
        SQL
      }.freeze

      def initialize(db)
        @db = db
      end

      def events
        all = SOURCES.map { |operation, source| "SELECT '#{operation}' AS operation, e.* FROM (#{source}) AS e" }
        @db.fetch(all.join(" UNION ALL ")).map { event(it) }.sort_by(&:at)
      end

      def buyers = @db[Sequel[:identity][:buyer_accounts]].select_hash(:buyer_id, :created_at)
      def shops = @db[Sequel[:onboarding][:merchants]].select_hash(:id, :created_at)

      private

      def event(row)
        about = row.except(:reference_id, :outcome, :disputed_at)
        Event.new(row: about, **row.slice(:reference_id, :outcome, :disputed_at))
      end
    end
  end
end
