# frozen_string_literal: true

module GiftCards
  # What a shop sold and still owes. A card that was refunded whole counts no more.
  module Results
    SQL = <<~SQL
      WITH refunded AS (
        SELECT r.order_id, sum(r.amount)::INT8 AS amount FROM gifts.cards g JOIN payments.refunds r ON r.order_id = g.order_id
         WHERE g.merchant_id = :merchant_id AND r.status IN ('PENDING', 'SUCCEEDED') GROUP BY r.order_id
      )
      SELECT count(*) FILTER (WHERE c.paid > COALESCE(r.amount, 0)) AS sold,
             COALESCE(sum(c.paid - COALESCE(r.amount, 0)), 0)::INT8 AS taken,
             COALESCE(sum(c.balance + c.held), 0)::INT8 AS unspent
        FROM prepaid.credits c LEFT JOIN refunded r ON r.order_id = c.order_id
       WHERE c.merchant_id = :merchant_id AND c.kind = 'GIFT_CARD' AND c.status IN ('ACTIVE', 'FROZEN')
    SQL

    module_function

    def call(db, merchant_id)
      credits = Prepaid::CREDITS.as(:c)
      cards = db[credits].join(CARDS.as(:g), credit_id: :id).where(Sequel[:c][:merchant_id] => merchant_id, kind: "GIFT_CARD")
                         .exclude(status: "WAITING").reverse(Sequel[:c][:created_at]).limit(LISTED)
                         .select(:credit_id, Sequel[:c][:order_id], :last4, :claimed_at, :currency, :value, :balance, :held,
                                 :status, Sequel[:c][:created_at]).all
      { cards:, **db[SQL, { merchant_id: }].first }
    end
  end
end
