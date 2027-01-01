# frozen_string_literal: true

module Reports
  module Analytics
    # Turns journals into rows for ClickHouse, by the same sums the reports make
    # from the ledger themselves (Sums), only not added up by the day.
    module Rows
      # Where journals are found. Each says what happened to which balance of a shop, and when it was committed.
      MOVES = "moves AS MATERIALIZED (SELECT p.journal_id, a.purpose, p.currency, p.amount, p.created_at, " \
              "a.owner_id AS merchant_id, %<committed>s AS committed %<from>s)"
      COMMITTED = "floor(p.crdb_internal_mvcc_timestamp)::INT8"

      # A payment can have a leg for each way it was paid, and refunds of one order share its tax between
      # them. So with one of them come the others of its order, and all are made again.
      BY_ID = <<~SQL.freeze
        asked AS (SELECT DISTINCT id FROM unnest(:ids::UUID[]) AS id),
        about AS (
          SELECT j.reference_type, j.reference_id FROM asked INNER LOOKUP JOIN ledger.journals AS j ON j.id = asked.id
           WHERE j.reference_type IN ('payments.payment', 'payments.refund')),
        touched AS (
          SELECT p.order_id FROM about INNER LOOKUP JOIN payments.payments AS p ON p.id = about.reference_id
           WHERE about.reference_type = 'payments.payment'
          UNION
          SELECT r.order_id FROM about INNER LOOKUP JOIN payments.refunds AS r ON r.id = about.reference_id
           WHERE about.reference_type = 'payments.refund'),
        wanted AS (
          SELECT id FROM asked
          UNION
          SELECT p.journal_id FROM touched INNER LOOKUP JOIN payments.payments AS p ON p.order_id = touched.order_id
           WHERE p.journal_id IS NOT NULL
          UNION
          SELECT step.id FROM touched INNER LOOKUP JOIN payments.refunds AS r ON r.order_id = touched.order_id
           CROSS JOIN LATERAL (VALUES (r.journal_id), (r.return_journal_id), (r.resolution_journal_id)) AS step (id)
           WHERE step.id IS NOT NULL),
        #{format(MOVES, committed: COMMITTED, from: <<~FROM)}
           FROM wanted INNER LOOKUP JOIN ledger.postings@postings_pkey AS p ON p.journal_id = wanted.id
           INNER LOOKUP JOIN ledger.ledger_accounts AS a ON a.id = p.ledger_account_id
          WHERE a.owner_type = 'merchant'
        FROM
      SQL

      OF_SHOP = <<~SQL
        FROM ledger.ledger_accounts AS a
        INNER LOOKUP JOIN ledger.postings@postings_of_account AS p
               ON p.ledger_account_id = a.id AND p.created_at >= :starts AND p.created_at < :ends
        WHERE a.owner_type = 'merchant' AND a.owner_id = :merchant_id
      SQL
      STRETCH = format(MOVES, committed: "1::INT8", from: OF_SHOP)
      # Committed after a moment. The time a row carries is when its transaction began.
      SINCE = format(MOVES, committed: COMMITTED,
                            from: "#{OF_SHOP} AND floor(p.crdb_internal_mvcc_timestamp)::INT8 > :moment::INT8")

      MADE = <<~SQL.freeze
        whose AS (
          SELECT journal_id, min(merchant_id::STRING)::UUID AS merchant_id, max(committed) AS committed FROM moves GROUP BY 1),
        sources AS (
          SELECT IF(e.type = 'payment', e.order_id, e.journal_id) AS source, min(e.at) AS at,
                 min(w.merchant_id::STRING)::UUID AS merchant_id, max(w.committed) AS committed
            FROM events AS e JOIN whose AS w ON w.journal_id = e.journal_id
           WHERE e.type IN ('payment', 'refund', 'refund_failed') GROUP BY 1),
        made_events AS (
          SELECT e.journal_id, w.merchant_id, e.at, e.currency, e.type, e.method, e.channel, e.location_id, e.orders, e.gross, e.fee,
                 e.reward, e.net - e.gross - e.fee - e.reward AS prepaid, e.net, w.committed, :made::INT8 AS made
            FROM events AS e JOIN whose AS w ON w.journal_id = e.journal_id),
        made_items AS (
          SELECT s.merchant_id, s.at, i.source, i.currency, i.refunded, i.kind, COALESCE(i.product_id, '#{Reports::NOWHERE}') AS product_id,
                 i.name, i.detail, COALESCE(i.tax_name, '') AS tax_name, COALESCE(i.tax_ppm, 0) AS tax_ppm, i.channel, i.location_id,
                 i.quantity, i.amount, i.tax, s.committed, :made::INT8 AS made
            FROM (#{Sums.itemized(sold: 'sums.order_id AS source', refunded: 'journal_id AS source')}) AS i
            JOIN sources AS s ON s.source = i.source),
        made_changes AS (
          SELECT merchant_id, min(created_at) AS at, journal_id, currency, purpose, sum(amount)::INT8 AS change,
                 max(committed) AS committed, :made::INT8 AS made
            FROM moves GROUP BY merchant_id, journal_id, currency, purpose)
        SELECT #{%w[events items changes].map { "(SELECT string_agg(to_json(m)::STRING, e'\\n') FROM made_#{it} AS m) AS #{it}" }.join(', ')}
          FROM (VALUES (1)) AS once
      SQL

      module_function

      # {events:, items:, changes:}, each rows as JSON, one a line, or nil.
      def of_journals(db, ids, made:) = make(db, BY_ID, ids: Sequel.lit("ARRAY[#{ids.map { db.literal(it) }.join(',')}]"), made:)

      # Everything of a shop between two times, as it was at a moment.
      def of_stretch(db, merchant_id, starts:, ends:, as_of:)
        make(db, STRETCH, "AS OF SYSTEM TIME '#{as_of}'", merchant_id:, starts:, ends:, made: as_of.to_i)
      end

      # What was committed after a moment, by transactions that began at :starts or later.
      def since(db, merchant_id, moment:, starts:, ends:)
        make(db, SINCE, merchant_id:, moment:, starts:, ends:, made: moment)
      end

      def make(db, moves, as_of = nil, **)
        db.fetch("WITH #{moves}, #{Sums::EXPLAINED.chomp}, #{MADE} #{as_of}", **).first
      end
    end
  end
end
