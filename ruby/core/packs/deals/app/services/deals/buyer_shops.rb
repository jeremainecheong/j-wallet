# frozen_string_literal: true

module Deals
  # The shops a buyer's wallet names under deals: where they have money to
  # spend, and those they bought from lately that sell deals.
  module BuyerShops
    # How many of their latest purchases to look at, and how many shops to name.
    LATEST = 50
    MOST = 12
    NONE = { held: 0, frozen: 0 }.freeze

    LATELY_SQL = <<~SQL
      WITH paid AS (
        (SELECT p.order_id, p.created_at FROM wallet.wallets w JOIN payments.payments p ON p.wallet_id = w.id
          WHERE w.owner_id = :buyer_id ORDER BY p.created_at DESC LIMIT :latest)
        UNION ALL
        (SELECT a.order_id, a.created_at FROM payments.payment_attempts a
          WHERE a.buyer_id = :buyer_id AND a.kind = 'ORDER' AND a.status = 'CAPTURED'
          ORDER BY a.created_at DESC LIMIT :latest)
      )
      SELECT o.merchant_id, max(paid.created_at) AS at FROM paid JOIN orders.orders o ON o.id = paid.order_id GROUP BY o.merchant_id
    SQL

    module_function

    def call(db, buyer_id)
      return [] unless Jwallet::Shared::Ids.uuid?(buyer_id)

      held = Prepaid.held_by(db, buyer_id)
      visited = db[LATELY_SQL, { buyer_id:, latest: LATEST }].as_hash(:merchant_id, :at)
      offers = db[OFFERS].where(merchant_id: visited.keys | held.map { it[:merchant_id] }, status: "ACTIVE").order(:price, :id)
                         .all.select { Features.on?("deals", it[:merchant_id]) }
                         .group_by { it.values_at(:merchant_id, :currency) }
      named(db, shops(held.to_h { [it.values_at(:merchant_id, :currency), it] }, offers, visited))
    end

    # Most to spend first, then the latest visit. The ids settle a tie, so that two looks never show another order.
    def shops(held, offers, visited)
      found = (held.keys | offers.keys).map do |shop|
        { merchant_id: shop.first, currency: shop.last, offers: offers.fetch(shop, []),
          **held.fetch(shop, NONE).slice(:held, :frozen) }
      end
      found.sort_by { [-it[:held], -visited[it[:merchant_id]].to_f, *it.values_at(:merchant_id, :currency)] }.first(MOST)
    end

    def named(db, shops)
      names = db[Merchants::TABLE].where(id: shops.map { it[:merchant_id] }).as_hash(:id, :name)
      shops.map { { **it, name: names[it[:merchant_id]] } }
    end
    private_class_method :shops, :named
  end
end
