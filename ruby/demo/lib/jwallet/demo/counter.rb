# frozen_string_literal: true

require "securerandom"

module Jwallet
  module Demo
    # The till at a shop's counter.
    class Counter
      def initialize(actions, till = Catalog::TILL)
        @actions = actions
        @db = actions.db
        @till = till
        @shop = Catalog.shop(till.shop)
      end

      # Puts the shop's items on its till and lets customers tip.
      def open
        ::Till.set_tips(@db, merchant_id:, tips: true)
        @till.items.each do |name, price|
          tax_rate_id = ::Tax::UNTAXED if Catalog::UNTAXED.include?(name)
          ::Till.save_item(@db, merchant_id:, name:, price:, tax_rate_id:)
          Timeline.pass(20)
        end
      end

      # Rings up [[name, price], ...]; the customer scans the code and adds a tip. Returns their order's id.
      def order(basket, tip)
        on_sale = ::Till.open(@db, merchant_id:)[:items].to_h { |item| [item[:name], item[:id]] }
        lines = basket.tally.map { |(name, _), quantity| { item_id: on_sale.fetch(name), quantity: } }
        subtotal = basket.sum(&:last) + Catalog.counter_tax(basket)
        id = ::Till::Sales.create(@db, actor: Actions::ACTOR, key: SecureRandom.uuid, merchant_id:, lines:, subtotal:,
                                       taken_by: cashier)
        Timeline.pass(20)
        code = ::Till::Sales.find!(@db, merchant_id:, id:)[:code]
        ::Till::Sales.open_order(@db, code:, tip:, total: subtotal + tip)[:id]
      end

      private

      def merchant_id = @actions.world.shop(@shop).fetch("merchant_id")

      def cashier
        @db[Accounts::USERS].where(email: "#{@till.staff.sample}@#{@shop.domain}").get(:id)
      end
    end
  end
end
