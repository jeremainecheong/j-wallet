# frozen_string_literal: true

module Jwallet
  module Demo
    # How a buyer pays: what they do when the wallet is short, a card is
    # declined or they change their mind at the till. Shared by history and
    # live activity.
    class Customer
      SMALLEST_CARD_PAYMENT = 50 # Stripe's minimum
      TOP_UPS = [2000, 5000, 5000, 10_000, 10_000, 20_000].freeze

      attr_reader :rng

      def initialize(actions, rng: Random.new)
        @actions = actions
        @rng = rng
      end

      # Returns the Sale, or nil when they walked away.
      def buy(purchase)
        shop, buyer, item, amount = purchase.to_h.values_at(:shop, :buyer, :item, :amount)
        return buy_from_link(purchase) if purchase.link

        pay_ahead(shop, buyer) unless purchase.twist
        return book(shop, buyer, item, amount) if shop.trait?("captures_later")

        order_id = @actions.order(shop, item, amount)
        return if purchase.twist == "abandoned"

        if purchase.twist == "declined"
          card = Actions::DECLINES.sample(random: @rng)
          declined = @actions.pay(shop, buyer, item, order_id, amount, from_wallet: 0, card:, prepaid: false)
          return declined if @rng.rand < 0.3

          Timeline.pass(@rng.rand(40..200))
        else
          amount = after_code(shop, order_id, buyer, amount)
        end
        disputed = purchase.twist == "disputed"
        from_wallet = disputed ? 0 : wallet_share(buyer, amount)
        @actions.pay(shop, buyer, item, order_id, amount, from_wallet:, prepaid: !disputed)
      end

      # Pays at the counter with their phone. Most have an account; the rest pay by card.
      def buy_at_counter(sale)
        shop, buyer, basket, tip, stand = sale.to_h.values_at(:shop, :buyer, :basket, :tip, :stand)
        item = sale.item
        amount = sale.amount
        pay_ahead(shop, buyer) unless buyer.guest?
        order_id = @actions.counter.order(basket, tip, stand)
        amount = after_code(shop, order_id, buyer, amount)
        return @actions.pay_as_guest(shop, item, order_id, amount, Catalog::CARDS.sample(random: @rng)) if buyer.guest?

        @actions.pay(shop, buyer, item, order_id, amount, from_wallet: wallet_share(buyer, amount))
      end

      # Orders ahead in the online store and pays. Returns the Sale and the store's id for the order.
      def order_ahead(order, takeaway, later: false)
        shop, buyer, basket = order.to_h.values_at(:shop, :buyer, :basket)
        placed = takeaway.order(buyer, basket, later:)
        Timeline.pass(@rng.rand(15..60))
        facts = [placed[:order_id], placed[:amount]]
        card = Catalog::CARDS.sample(random: @rng)
        sale = @actions.pay_as_guest(shop, order.item, *facts, card) if buyer.guest?
        sale ||= @actions.pay(shop, buyer, order.item, *facts, from_wallet: wallet_share(buyer, placed[:amount]))
        [sale, placed[:id]]
      end

      # Adds money the way people do, in round amounts, within their limits.
      def top_up(buyer, at_least: 0)
        amount = TOP_UPS.sample(random: @rng)
        amount = at_least.ceil(-3) if amount < at_least
        @actions.top_up(buyer, amount)
      rescue Identity::LimitExceeded
        false
      ensure
        Timeline.pass(@rng.rand(30..240))
      end

      private

      # Regulars take the shop's deal now and then. Ines, whom visitors sign in as, leaves it for them to try.
      def pay_ahead(shop, buyer)
        return if buyer == Catalog::INES || @rng.rand >= Prepaying::DEAL_CHANCE

        offer = @actions.deals_for(shop, buyer).sample(random: @rng) or return
        @actions.buy_deal(shop, buyer, offer, from_wallet: wallet_share(buyer, offer[:price]))
        Timeline.pass(@rng.rand(20..90))
      end

      # Some people have a code from the shop. Returns what they pay.
      def after_code(shop, order_id, buyer, amount)
        return amount unless @rng.rand < Catalog::CODE_CHANCE

        @actions.use_code(shop, order_id, buyer.guest? ? nil : buyer, amount)
      end

      def buy_from_link(purchase)
        shop, buyer, item, amount = purchase.to_h.values_at(:shop, :buyer, :item, :amount)
        order_id = @actions.order_from(purchase.link, amount) or return
        return @actions.pay_as_guest(shop, item, order_id, amount, Catalog::CARDS.sample(random: @rng)) if buyer.guest?

        @actions.pay(shop, buyer, item, order_id, amount, from_wallet: wallet_share(buyer, amount))
      end

      def book(shop, buyer, item, amount)
        order_id = @actions.order(shop, item, amount, intent: "AUTHORIZE")
        @actions.authorize(shop, buyer, item, order_id, amount)
      end

      def wallet_share(buyer, amount)
        return 0 unless pays_by_wallet?(buyer)

        balance = @actions.balance(buyer)
        return amount if balance >= amount
        return amount if amount < 25_000 && buyer.verified? && @rng.rand < 0.7 && top_up(buyer, at_least: amount - balance)

        share = [balance - (balance % 100), amount - SMALLEST_CARD_PAYMENT].min
        share >= 500 ? share : 0 # the rest goes on the card
      end

      def pays_by_wallet?(buyer) = @rng.rand < { "wallet" => 0.85, "mixed" => 0.45, "card" => 0.1 }.fetch(buyer.habit)
    end
  end
end
