# frozen_string_literal: true

module Reports
  # The SQL that turns a stretch of a shop's ledger into the rows of
  # reports.hours, items and accounts. The rollup stores what it gives for
  # finished days; for today the reports run it as it is, so both are the same
  # sums. It joins the tables that say what a journal was for by SQL, like
  # Payouts::Statement, because a day has too many to look up one by one.
  #
  # Parameters: merchant_id, zone, starts and ends (times).
  module Sums
    MOVES = <<~SQL
      moves AS MATERIALIZED (
        SELECT p.journal_id, a.purpose, p.currency, p.amount, p.created_at
          FROM ledger.ledger_accounts AS a
          INNER LOOKUP JOIN ledger.postings@postings_of_account AS p
                 ON p.ledger_account_id = a.id AND p.created_at >= :starts AND p.created_at < :ends
         WHERE a.owner_type = 'merchant' AND a.owner_id = :merchant_id)
    SQL

    # Every journal that changed what the shop has in all, and every payment
    # and refund even if it did not (a reward or a gift card paid for it).
    # Moves between the shop's own accounts are left out: a release, a hold, a
    # reward set aside. So a reward counts when it is spent.
    #
    # A journal is a payment's own only if the payment says so; one that sets
    # a reward aside names the same payment.
    EXPLAINED = <<~SQL.freeze
      journals AS (
        SELECT journal_id, currency, min(created_at) AS at, sum(amount)::INT8 AS net FROM moves GROUP BY journal_id, currency),
      explained AS (
        SELECT m.*, pay.id AS payment_id, ref.id AS refund_id, ref.journal_id = m.journal_id AS refunding,
               COALESCE(pay.amount, ref.amount, po.amount) AS amount, COALESCE(pay.fee, 0) AS payment_fee,
               COALESCE(pay.reward_amount, ref.reward_amount, 0) AS reward_amount, po.id AS payout_id,
               COALESCE(pay.order_id, ref.order_id, disputed.order_id) AS order_id,
               COALESCE(pay.method, refunded.method, disputed.method, '') AS method,
               d.id AS dispute_id, j.kind, j.reference_id
          FROM journals AS m
          INNER LOOKUP JOIN ledger.journals AS j ON j.id = m.journal_id
          LEFT LOOKUP JOIN payments.payments AS pay
                 ON j.reference_type = 'payments.payment' AND pay.id = j.reference_id AND pay.journal_id = j.id
          LEFT LOOKUP JOIN payments.refunds AS ref ON j.reference_type = 'payments.refund' AND ref.id = j.reference_id
          LEFT LOOKUP JOIN payments.payments AS refunded ON refunded.id = ref.payment_id
          LEFT LOOKUP JOIN funds.payouts AS po ON j.reference_type = 'funds.payout' AND po.id = j.reference_id
          LEFT LOOKUP JOIN funds.holds AS h ON j.reference_type = 'funds.hold' AND h.id = j.reference_id
          LEFT LOOKUP JOIN cases.disputes AS d
                 ON d.id = CASE WHEN j.reference_type = 'dispute' THEN j.reference_id
                                WHEN h.reference_type = 'cases.dispute' THEN h.reference_id END
          LEFT LOOKUP JOIN payments.payments AS disputed ON disputed.id = d.payment_id
         WHERE m.net <> 0 OR pay.id IS NOT NULL OR ref.journal_id = m.journal_id),
      sized AS (
        SELECT *,
               CASE WHEN payment_id IS NOT NULL THEN 'payment'
                    WHEN refund_id IS NOT NULL THEN IF(refunding, 'refund', 'refund_failed')
                    WHEN dispute_id IS NOT NULL THEN IF(kind = 'dispute_fee', 'dispute_fee', 'dispute')
                    WHEN payout_id IS NOT NULL THEN 'payout'
                    ELSE 'other' END AS type,
               CASE WHEN payment_id IS NOT NULL THEN amount
                    WHEN refund_id IS NOT NULL THEN IF(refunding, -amount, amount)
                    WHEN payout_id IS NOT NULL THEN sign(net::DECIMAL)::INT8 * amount
                    ELSE net END AS gross,
               CASE WHEN payment_id IS NOT NULL THEN -reward_amount
                    WHEN refund_id IS NOT NULL THEN IF(refunding, reward_amount, -reward_amount)
                    ELSE 0 END AS reward
          FROM explained),
      events AS MATERIALIZED (
        SELECT s.journal_id, s.at, s.currency, s.type, s.method, s.order_id, s.reference_id, s.net, s.gross, s.reward,
               CASE WHEN s.payment_id IS NOT NULL THEN -s.payment_fee
                    WHEN s.payout_id IS NOT NULL THEN s.net - s.gross
                    ELSE 0 END AS fee,
               CASE WHEN o.id IS NULL THEN ''
                    WHEN t.id IS NOT NULL THEN 'TILL'
                    WHEN o.payment_link_id IS NOT NULL THEN 'LINK'
                    WHEN o.subscription_charge_id IS NOT NULL THEN 'SUBSCRIPTION'
                    WHEN o.invoice_id IS NOT NULL THEN 'INVOICE'
                    WHEN pickup.id IS NOT NULL THEN 'STORE'
                    ELSE 'ONLINE' END AS channel,
               COALESCE(o.location_id, '#{NOWHERE}'::UUID) AS location_id, o.merchant_reference,
               IF(s.type = 'payment' AND row_number() OVER (PARTITION BY s.order_id, s.type ORDER BY s.at, s.journal_id) = 1, 1, 0)
                 AS orders
          FROM sized AS s
          LEFT LOOKUP JOIN orders.orders AS o ON o.id = s.order_id
          LEFT LOOKUP JOIN orders.till_sales AS t ON t.order_id = o.id
          LEFT LOOKUP JOIN orders.store_orders AS pickup ON pickup.order_id = o.id)
    SQL
    EVENTS = "#{MOVES.chomp},\n#{EXPLAINED}".freeze

    DAY = "(at AT TIME ZONE :zone)::DATE"

    # What is left of net once gross, fee and reward are taken off is what a
    # gift card had paid for before.
    HOURLY = <<~SQL.freeze
      SELECT #{DAY} AS day, extract(HOUR FROM at AT TIME ZONE :zone)::INT4 AS hour, currency, type, method, channel, location_id,
             count(*) AS count, sum(orders)::INT8 AS orders, sum(gross)::INT8 AS gross, sum(fee)::INT8 AS fee,
             sum(reward)::INT8 AS reward, sum(net - gross - fee - reward)::INT8 AS prepaid, sum(net)::INT8 AS net
        FROM events GROUP BY 1, 2, 3, 4, 5, 6, 7
    SQL
    HOURS = "WITH #{EVENTS} #{HOURLY}".freeze

    CHANGED = <<~SQL
      SELECT (created_at AT TIME ZONE :zone)::DATE AS day, currency, purpose, sum(amount)::INT8 AS change
        FROM moves GROUP BY 1, 2, 3 HAVING sum(amount) <> 0
    SQL
    ACCOUNTS = "WITH #{MOVES} #{CHANGED}".freeze

    # The lines of the orders in `sums` (order_id, taken), as paid. An order
    # captured for less than it was made for has its lines cut in proportion:
    # each ends where its share of the running total rounds to, so they always
    # add up to what was taken. An order without lines is one line of itself.
    LINES = <<~SQL
      lines AS (
        SELECT s.order_id, COALESCE(l.position, 0) AS position, COALESCE(l.kind, 'AMOUNT') AS kind, l.product_id,
               IF(COALESCE(l.kind, 'AMOUNT') = 'AMOUNT', '', l.name) AS name, COALESCE(l.detail, '') AS detail,
               l.tax_name, l.tax_ppm, COALESCE(l.quantity, 1) AS quantity, COALESCE(l.amount, o.amount) AS was,
               COALESCE(l.tax, 0) AS was_tax, s.taken, o.amount AS ordered,
               sum(COALESCE(l.amount, o.amount)) OVER (PARTITION BY s.order_id ORDER BY l.position) AS upto
          FROM sums AS s
          INNER LOOKUP JOIN orders.orders AS o ON o.id = s.order_id
          LEFT LOOKUP JOIN orders.order_lines AS l ON l.order_id = s.order_id),
      cut AS (
        SELECT *, IF(taken = ordered, was,
                     (round(upto * taken / ordered) - round((upto - was) * taken / ordered))::INT8) AS amount FROM lines),
      taxed AS (
        SELECT *, CASE WHEN amount = was THEN was_tax WHEN was = 0 THEN 0
                       ELSE round(was_tax::DECIMAL * amount / was)::INT8 END AS tax FROM cut)
    SQL

    # What is sold and refunded, added up by the first column: the day, or what
    # Analytics::Rows keeps apart.
    SOLD = <<~SQL
      WITH sums AS (
        SELECT order_id, sum(gross)::INT8 AS taken, min(at) AS at, min(currency) AS currency, min(channel) AS channel,
               min(location_id::STRING)::UUID AS location_id
          FROM events WHERE type = 'payment' GROUP BY order_id),
      %<lines>s
      SELECT %<by>s, sums.currency, false AS refunded, kind, product_id, name, detail, tax_name, tax_ppm, channel,
             location_id, sum(quantity)::INT8 AS quantity, sum(amount)::INT8 AS amount, sum(tax)::INT8 AS tax
        FROM taxed JOIN sums ON sums.order_id = taxed.order_id
       GROUP BY 1, 2, 4, 5, 6, 7, 8, 9, 10, 11
    SQL

    # A refund is of an amount, not of an item, so it is shared over the kinds
    # of line and tax rates of its order. An order's refunds are taken as one
    # running total: a share is where it stands after the refund less where it
    # stood before, so refunding all of an order, in any number of parts, takes
    # back exactly the tax that was charged.
    REFUNDED = <<~SQL
      WITH now_refunded AS (SELECT * FROM events WHERE type IN ('refund', 'refund_failed')),
      steps AS (
        SELECT r.order_id, step.journal_id, step.amount, j.created_at
          FROM (SELECT DISTINCT order_id FROM now_refunded) AS n
          INNER LOOKUP JOIN payments.refunds AS r ON r.order_id = n.order_id
          CROSS JOIN LATERAL (
            VALUES (r.journal_id, r.amount),
                   (COALESCE(r.return_journal_id, IF(r.status = 'FAILED', r.resolution_journal_id, NULL)), -r.amount)
          ) AS step (journal_id, amount)
          INNER LOOKUP JOIN ledger.journals AS j ON j.id = step.journal_id),
      running AS (
        SELECT order_id, journal_id, amount,
               sum(amount) OVER (PARTITION BY order_id ORDER BY created_at, journal_id) AS after FROM steps),
      sums AS (
        SELECT n.order_id, sum(p.amount)::INT8 AS taken
          FROM (SELECT DISTINCT order_id FROM now_refunded) AS n
          INNER LOOKUP JOIN payments.payments AS p ON p.order_id = n.order_id AND p.status = 'SUCCEEDED'
         GROUP BY n.order_id),
      %<lines>s,
      shares AS (
        SELECT order_id, taken, kind, tax_name, tax_ppm, sum(amount) AS amount, sum(tax) AS tax,
               sum(sum(amount)) OVER (PARTITION BY order_id ORDER BY kind, tax_name, tax_ppm) AS upto
          FROM taxed GROUP BY order_id, taken, kind, tax_name, tax_ppm),
      parts AS (
        SELECT n.*, s.kind, s.tax_name, s.tax_ppm, s.amount AS share, s.tax AS share_tax,
               round(r.after * s.upto / s.taken) - round(r.after * (s.upto - s.amount) / s.taken) AS after,
               round((r.after - r.amount) * s.upto / s.taken)
                 - round((r.after - r.amount) * (s.upto - s.amount) / s.taken) AS before
          FROM now_refunded AS n
          JOIN running AS r ON r.journal_id = n.journal_id
          JOIN shares AS s ON s.order_id = n.order_id)
      SELECT %<by>s, currency, true AS refunded, kind, NULL::UUID AS product_id, '' AS name, '' AS detail, tax_name,
             tax_ppm, channel, location_id, 0 AS quantity, sum(before - after)::INT8 AS amount,
             sum(IF(share = 0, 0, round(share_tax * before / share) - round(share_tax * after / share)))::INT8 AS tax
        FROM parts GROUP BY 1, 2, 4, 8, 9, 10, 11
    SQL

    def self.itemized(sold: "#{DAY} AS day", refunded: sold)
      "(#{format(SOLD, by: sold, lines: LINES)}) UNION ALL (#{format(REFUNDED, by: refunded, lines: LINES)})"
    end
    ITEMIZED = itemized.freeze
    ITEMS = "WITH #{EVENTS} #{ITEMIZED}".freeze

    # The rows of each table, from the events of a statement that has gathered them.
    SHARED = { hours: HOURLY, items: ITEMIZED, accounts: CHANGED }.freeze

    # One row per event, for a file of every transaction.
    ENTRIES = <<~SQL.freeze
      WITH #{EVENTS}
      SELECT journal_id, at, type, method, channel, location_id, currency, order_id, merchant_reference, reference_id,
             gross, fee, reward, net - gross - fee - reward AS prepaid, net
        FROM events ORDER BY at, journal_id
    SQL

    # When the :size-th change from :starts on was made, so that a page of
    # entries reads no more of the ledger than it shows. NULL when there are fewer.
    PAGE_ENDS = <<~SQL
      SELECT p.created_at FROM ledger.ledger_accounts AS a
        CROSS JOIN LATERAL (
          SELECT created_at FROM ledger.postings@postings_of_account
           WHERE ledger_account_id = a.id AND created_at >= :starts AND created_at < :ends
           ORDER BY created_at LIMIT :size) AS p
       WHERE a.owner_type = 'merchant' AND a.owner_id = :merchant_id
       ORDER BY p.created_at OFFSET :size - 1 LIMIT 1
    SQL
  end
end
