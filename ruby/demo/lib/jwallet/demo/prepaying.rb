# frozen_string_literal: true

module Jwallet
  module Demo
    # Paying a shop ahead, with one of its deals or a gift card, and spending that first.
    module Prepaying
      # Prepaid deals: the day a shop starts them, and what each costs and is worth.
      DEALS = {
        "fern-and-field" => [60, [[50_00, 55_00], [100_00, 115_00]]],
        "marrow-street-bakery" => [90, [[25_00, 28_00]]]
      }.freeze
      # How often someone with nothing left at such a shop buys one.
      DEAL_CHANCE = 0.2

      # What the shop sells ahead, for someone with nothing left there.
      def deals_for(shop, buyer)
        return [] unless DEALS.key?(shop.slug) && prepaid(shop, buyer).empty?

        Deals.on_offer(db, merchant_id: world.shop(shop).fetch("merchant_id"), currency: Actions::CURRENCY)
      end

      def buy_deal(shop, buyer, offer, from_wallet:)
        order_id = Deals.buy(db, actor: Actions::ACTOR, key: key, offer_id: offer[:id], buyer_id: id_of(buyer))
        pay(shop, buyer, Deals.name(offer), order_id, offer[:price], from_wallet:, prepaid: false)
      end

      # Returns the card's code, or nil when the shop sells none or the bank refuses.
      def buy_gift_card(shop, from, to, amount, message)
        seller = GiftCards.shop(db, world.shop(shop).fetch("merchant_id"))
        return unless seller[:enabled]

        words = { from_name: from.first_name, to_name: to.first_name, message: }
        order_id = GiftCards.buy(db, actor: Actions::ACTOR, key: key, shop_code: seller[:code], amount:, buyer_id: id_of(from),
                                     **words)
        Timeline.pass(90)
        pay(shop, from, "Gift card", order_id, amount, from_wallet: 0, prepaid: false)
        GiftCards.sold!(db, order_id)[:code]
      end

      def save_gift_card(buyer, code) = GiftCards.claim(db, code:, buyer_id: id_of(buyer))

      private

      def prepaid(shop, buyer)
        Prepaid.usable(db, merchant_id: world.shop(shop).fetch("merchant_id"), owner_id: id_of(buyer), currency: Actions::CURRENCY)
      end

      # Puts what the buyer has at this shop on the order. Returns what is left to pay.
      def use_prepaid(shop, buyer, order_id, amount)
        credits = prepaid(shop, buyer)
        left = amount - credits.sum { it[:balance] }
        # None there, or it would leave less than a card can take.
        return amount if credits.empty? || left.between?(1, Customer::SMALLEST_CARD_PAYMENT - 1)

        credit_ids = credits.map { it[:id] }
        Orders.due(Jwallet::Shared::Db.transaction(db) { Prepaid.put_own!(db, order_id:, credit_ids:, buyer_id: id_of(buyer)) })
      end

      def pay_from_prepaid(order_id:, buyer:, **facts)
        Payments.pay_with_prepaid(db, actor: Actions::ACTOR, key: key, order_id:, buyer_id: id_of(buyer))
        sale({ order_id:, buyer:, **facts }, 0, nil)
      end
    end
  end
end
