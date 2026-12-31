# frozen_string_literal: true

require "json"

module Payouts
  # What a payout is made of, as its owner thinks of it: the sales, fees,
  # refunds, disputes and reserves behind it, adding up to the cent.
  #
  # Explanation shows the postings a payout claimed on the merchant's
  # available account; most of those are releases, each one sum for a day of
  # sales. Here a release is opened into the pending postings it released
  # (funds.release_items), less what it kept in reserve. Every other claimed
  # posting is a line itself. A payout claims whole postings, so two kinds of
  # line are its own: the fee of an instant one, and what it gave back to the
  # balance (kept), which the payout that claims it later shows as carried
  # over. Since a release's amount is the sum of its items, the lines always
  # add up to the payout.
  #
  # A read model only. It joins the tables that own each kind of reference by
  # SQL instead of calling their packs, because those packs depend on this one.
  class Statement
    DEFAULT_LIMIT = 100
    MAX_LIMIT = 1000
    SUMMARIES = Sequel[:funds][:payout_summaries]
    # Lines from which on a summary is worth keeping.
    MANY = 500

    # The payout's own postings on the balance: what it took, and what it gave
    # back. One lookup per journal; joining on IN (three columns) would read
    # every posting there is.
    OWN_FROM = <<~SQL
      (SELECT *, unnest(ARRAY[journal_id, remainder_journal_id, waive_journal_id]) AS own_journal_id
         FROM funds.payouts WHERE id = :payout_id) AS po
      INNER LOOKUP JOIN ledger.postings AS p
             ON p.journal_id = po.own_journal_id AND (p.amount < 0) = (p.journal_id = po.journal_id)
    SQL

    # The reserve a release kept is no posting of its own on available, so it
    # takes the id of the release's posting there, which is not a line.
    LINES_SQL = <<~SQL.freeze
      items AS MATERIALIZED (
        SELECT i.posting_id AS id, i.amount, p.created_at, j.kind, j.reference_type, j.reference_id
          FROM funds.payout_items AS i
          INNER LOOKUP JOIN ledger.postings AS p ON p.journal_id = i.journal_id AND p.id = i.posting_id
          INNER LOOKUP JOIN ledger.journals AS j ON j.id = i.journal_id
         WHERE i.payout_id = :payout_id),
      lines AS (
        SELECT id, amount, created_at, kind, reference_type, reference_id FROM items WHERE kind <> 'funds_release'
        UNION ALL
        SELECT p.id, p.amount, p.created_at, j.kind, j.reference_type, j.reference_id
          FROM items
          INNER LOOKUP JOIN funds.release_items AS ri ON ri.release_id = items.reference_id
          INNER LOOKUP JOIN ledger.postings AS p ON p.journal_id = ri.journal_id AND p.id = ri.posting_id
          INNER LOOKUP JOIN ledger.journals AS j ON j.id = p.journal_id
         WHERE items.kind = 'funds_release' AND j.kind <> 'funds_release'
        UNION ALL
        SELECT items.id, -r.reserved, items.created_at, 'rolling_reserve', 'funds.release', r.id
          FROM items INNER LOOKUP JOIN funds.releases AS r ON r.id = items.reference_id
         WHERE items.kind = 'funds_release' AND r.reserved > 0
        UNION ALL
        SELECT p.id, IF(p.journal_id = po.journal_id, -po.fee, -p.amount), p.created_at,
               IF(p.journal_id = po.journal_id, 'payout_fee', 'payout_kept'), 'funds.payout', po.id
          FROM #{OWN_FROM}
         WHERE p.journal_id <> po.journal_id OR po.fee > 0)
    SQL

    TYPE_SQL = <<~SQL
      CASE
        WHEN l.kind LIKE 'reward_%' THEN IF(l.amount < 0, 'reward', 'reward_returned')
        WHEN l.kind IN ('prepaid_sold', 'prepaid_restored') THEN 'prepaid'
        WHEN l.kind = 'prepaid_cancelled' THEN 'prepaid_returned'
        WHEN pay.id IS NOT NULL THEN 'payment'
        WHEN l.reference_type = 'payments.refund' THEN IF(l.amount < 0, 'refund', 'refund_failed')
        WHEN l.kind = 'dispute_fee' THEN 'dispute_fee'
        WHEN h.reference_type = 'cases.dispute' THEN IF(l.amount < 0, 'dispute', 'dispute_released')
        WHEN l.kind = 'rolling_reserve' THEN 'reserve'
        WHEN h.kind = 'RESERVE' THEN IF(l.amount < 0, 'reserve', 'reserve_released')
        WHEN h.id IS NOT NULL THEN IF(l.amount < 0, 'hold', 'hold_released')
        WHEN l.kind = 'payout_kept' THEN 'kept'
        WHEN l.kind = 'payout_remainder' THEN 'carried_over'
        WHEN l.kind IN ('payout_fee', 'payout_fee_returned') THEN l.kind
        WHEN l.reference_type = 'funds.payout' THEN 'payout_returned'
        ELSE 'adjustment'
      END
    SQL

    # Setting a reward aside names the payment that earned it, whose fee is on the payment's own line.
    FEE_SQL = "IF(l.kind = 'reward_earned', 0, COALESCE(pay.fee, IF(l.kind = 'payout_fee', -l.amount, 0)))"

    # l is a set of lines; pay and h say what the type and fee depend on.
    TYPED_JOINS = <<~SQL
      LEFT LOOKUP JOIN payments.payments AS pay ON l.reference_type = 'payments.payment' AND pay.id = l.reference_id
      LEFT LOOKUP JOIN funds.holds AS h ON l.reference_type = 'funds.hold' AND h.id = l.reference_id
    SQL

    SUMMARY_SQL = <<~SQL.freeze
      WITH #{LINES_SQL}
      SELECT #{TYPE_SQL} AS type, count(*) AS count, sum(l.amount)::INT8 AS net, sum(#{FEE_SQL})::INT8 AS fee
        FROM lines AS l #{TYPED_JOINS}
       GROUP BY 1
    SQL

    # The page is cut before anything is looked up to explain it.
    PAGE_SQL = <<~SQL.freeze
      WITH #{LINES_SQL},
      l AS MATERIALIZED (
        SELECT * FROM lines WHERE (created_at, id) > (:after_at::TIMESTAMPTZ, :after_id::UUID)
         ORDER BY created_at, id LIMIT :limit),
      typed AS (
        SELECT l.*, #{TYPE_SQL} AS type, #{FEE_SQL} AS fee, pay.order_id AS paid_order_id,
               IF(l.reference_type = 'payments.refund', l.reference_id, NULL) AS refund_id,
               CASE WHEN l.reference_type = 'dispute' THEN l.reference_id
                    WHEN h.reference_type = 'cases.dispute' THEN h.reference_id END AS dispute_id
          FROM l #{TYPED_JOINS}),
      ordered AS (
        SELECT typed.*, COALESCE(paid_order_id, ref.order_id, disputed.order_id) AS order_id
          FROM typed
          LEFT LOOKUP JOIN payments.refunds AS ref ON ref.id = typed.refund_id
          LEFT LOOKUP JOIN cases.disputes AS d ON d.id = typed.dispute_id
          LEFT LOOKUP JOIN payments.payments AS disputed ON disputed.id = d.payment_id)
      SELECT ordered.id, ordered.type, ordered.amount AS net, ordered.fee, ordered.created_at, ordered.order_id,
             o.merchant_reference, COALESCE(ordered.dispute_id, ordered.reference_id) AS source_id
        FROM ordered LEFT LOOKUP JOIN orders.orders AS o ON o.id = ordered.order_id
       ORDER BY ordered.created_at, ordered.id
    SQL

    # A line's time, only if it is a line of this payout.
    CURSOR_SQL = <<~SQL.freeze
      SELECT p.created_at
        FROM (SELECT i.journal_id FROM funds.payout_items AS i WHERE i.posting_id = :id AND i.payout_id = :payout_id
              UNION ALL
              SELECT ri.journal_id FROM funds.release_items AS ri
                INNER LOOKUP JOIN funds.releases AS r ON r.id = ri.release_id
                INNER JOIN funds.payout_items AS i ON i.journal_id = r.journal_id AND i.payout_id = :payout_id
               WHERE ri.posting_id = :id
              UNION ALL
              SELECT p.journal_id FROM #{OWN_FROM} WHERE p.id = :id) AS found
        INNER LOOKUP JOIN ledger.postings AS p ON p.journal_id = found.journal_id AND p.id = :id
       LIMIT 1
    SQL

    OLDEST = ["0001-01-01T00:00:00Z", "00000000-0000-0000-0000-000000000000"].freeze

    # Which figure of the summary each type belongs to. A payment's fee is
    # taken out of its net and counted under fees, with an instant payout's own.
    PARTS = {
      "payments" => %w[payment], "refunds" => %w[refund refund_failed],
      "rewards" => %w[reward reward_returned], "prepaid" => %w[prepaid prepaid_returned],
      "disputes" => %w[dispute dispute_fee dispute_released],
      "held" => %w[hold hold_released reserve reserve_released],
      "carried_over" => %w[carried_over payout_fee_returned], "kept" => %w[kept], "other" => %w[payout_returned adjustment]
    }.freeze

    def initialize(db)
      @db = db
    end

    # Signed minor units that add up to the payout, and how many lines there are.
    def summary(payout)
      rows = types(payout).to_h { [it[:type], it] }
      parts = PARTS.transform_values { |types| rows.values_at(*types).compact.sum { it[:net] } }
      fees = rows.values.sum { it[:fee] }
      {
        "payments_minor" => parts["payments"] + rows.dig("payment", :fee).to_i, "fees_minor" => -fees,
        "refunds_minor" => parts["refunds"], "rewards_minor" => parts["rewards"], "prepaid_minor" => parts["prepaid"],
        "disputes_minor" => parts["disputes"], "held_minor" => parts["held"],
        "carried_over_minor" => parts["carried_over"], "kept_minor" => parts["kept"], "other_minor" => parts["other"],
        "payment_count" => rows.dig("payment", :count).to_i, "transaction_count" => rows.values.sum { it[:count] }
      }
    end

    # Lines, oldest first. Returns [lines as Hashes, has_more].
    def page(payout, limit:, starting_after:)
      limit = DEFAULT_LIMIT if limit.to_i.zero?
      raise InvalidRequest, "limit must be between 1 and #{MAX_LIMIT}" unless limit.between?(1, MAX_LIMIT)

      after_at, after_id = starting_after.to_s.empty? ? OLDEST : cursor(payout, starting_after)
      rows = @db.fetch(PAGE_SQL, payout_id: payout[:id], after_at:, after_id:, limit: limit + 1).all
      [rows.first(limit).map { line(it) }, rows.length > limit]
    end

    private

    # The summary by type. What a payout claimed never changes, so that of a
    # large one is kept after it was first added up. Only its own fee and what
    # it gave back can still come, and made_with says which of them were in.
    def types(payout)
      made_with = payout.values_at(:fee, :remainder_journal_id, :waive_journal_id).join(" ")
      kept = @db[SUMMARIES].where(payout_id: payout[:id], made_with:).get(:types)
      return JSON.parse(kept, symbolize_names: true) if kept

      rows = @db.fetch(SUMMARY_SQL, payout_id: payout[:id]).all
      if rows.sum { it[:count] } >= MANY
        row = { made_with:, types: rows.to_json }
        @db[SUMMARIES].insert_conflict(target: :payout_id, update: row).insert(payout_id: payout[:id], **row)
      end
      rows
    end

    def cursor(payout, id)
      at = @db.fetch(CURSOR_SQL, id:, payout_id: payout[:id]).get(:created_at) if Jwallet::Shared::Ids.uuid?(id)
      raise InvalidRequest, "starting_after must be one of this payout's transactions" unless at

      [at, id]
    end

    def line(row)
      {
        "id" => row[:id], "type" => row[:type], "amount_minor" => row[:net] + row[:fee], "fee_minor" => row[:fee],
        "net_minor" => row[:net], "order_id" => row[:order_id].to_s, "merchant_reference" => row[:merchant_reference].to_s,
        "source_id" => row[:source_id].to_s, "created_at" => row[:created_at].utc.iso8601
      }
    end
  end
end
