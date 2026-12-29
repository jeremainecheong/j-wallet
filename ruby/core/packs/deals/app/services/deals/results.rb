# frozen_string_literal: true

module Deals
  # How deals are doing: how many were sold and not taken back whole, what
  # customers paid for them less refunds, and what is still to be spent.
  module Results
    NONE = { sold: 0, taken: 0, unspent: 0 }.freeze

    SQL = <<~SQL
      WITH refunded AS (
        SELECT r.order_id, sum(r.amount)::INT8 AS amount FROM deals.sales s JOIN payments.refunds r ON r.order_id = s.order_id
         WHERE s.offer_id IN :ids AND r.status IN ('PENDING', 'SUCCEEDED') GROUP BY r.order_id
      )
      SELECT s.offer_id, count(*) FILTER (WHERE c.paid > COALESCE(r.amount, 0)) AS sold,
             sum(c.paid - COALESCE(r.amount, 0))::INT8 AS taken, sum(c.balance + c.held)::INT8 AS unspent
        FROM deals.sales s JOIN prepaid.credits c ON c.id = s.credit_id
        LEFT JOIN refunded r ON r.order_id = s.order_id
       WHERE s.offer_id IN :ids AND c.status IN ('ACTIVE', 'FROZEN')
       GROUP BY s.offer_id
    SQL

    module_function

    # {offer id => {sold:, taken:, unspent:}}
    def call(db, ids)
      return {} if ids.empty?

      found = db[SQL, { ids: }].as_hash(:offer_id)
      ids.to_h { |id| [id, NONE.to_h { |name, _| [name, found.dig(id, name).to_i] }] }
    end
  end
end
