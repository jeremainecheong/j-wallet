# frozen_string_literal: true

module Customers
  # What a shop sent and what followed.
  class Results
    LIMIT = 50

    FOLLOWED_SQL = <<~SQL
      SELECT m.campaign_id, count(DISTINCT m.id) AS sent, max(m.sent_at) AS last_sent_at,
             count(DISTINCT v.buyer_id) AS came_back, COALESCE(sum(v.paid - v.returned), 0)::INT8 AS sales
        FROM customers.messages m
        LEFT JOIN customers.visits v ON v.message_id = m.id AND v.kept
       WHERE m.campaign_id IN :ids GROUP BY m.campaign_id
    SQL
    NOTHING = { sent: 0, came_back: 0, sales: 0, last_sent_at: nil }.freeze

    def initialize(db, merchant_id)
      @db = db
      @directory = Directory.new(db, merchant_id)
      @merchant_id = merchant_id
    end

    # {campaigns: [row + sent, came_back, sales, customer], groups:, currency:, lapsed_days:}
    def call
      rows = @db[CAMPAIGNS].where(merchant_id: @merchant_id).reverse(:created_at).limit(LIMIT).all
      # What is on is always listed, however long ago it was turned on.
      rows |= @db[CAMPAIGNS].where(merchant_id: @merchant_id, status: "ON").all
      followed = rows.empty? ? {} : @db.fetch(FOLLOWED_SQL, ids: rows.map { it[:id] }).as_hash(:campaign_id)
      { campaigns: rows.map { |row| { **row, **followed.fetch(row[:id], NOTHING).except(:campaign_id) } },
        groups: @directory.counts, lapsed_days: Customers.lapsed_days(@db, @merchant_id),
        currency: @db[PEOPLE].where(merchant_id: @merchant_id).reverse(:last_visit_at).get(:currency) || "USD" }
    end
  end
end
