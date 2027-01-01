# frozen_string_literal: true

module Jwallet
  module Demo
    # The part of Actions that deals with things sold at an address of their
    # own, such as the class and the box on the example website.
    module Linking
      def open_link(link)
        merchant_id = world.shop(link.shop).fetch("merchant_id")
        price = { pricing: "FIXED", amount: link.amount }
        price = { pricing: "OPEN", minimum: 100, suggested: link.suggested } unless link.amount
        id = PaymentLinks.create(db, actor: Actions::ACTOR, key:, merchant_id:, title: link.title, description: link.description,
                                     currency: Actions::CURRENCY, quantity: link.quantity, **price)
        world.remember_link(link, "code" => PaymentLinks.find!(db, merchant_id:, id:)[:code])
      end

      # The order for one sale of it, or nil once it has sold out.
      def order_from(link, amount)
        PaymentLinks.open_order(db, actor: Actions::ACTOR, key:, code: world.link(link).fetch("code"), amount:).fetch("id")
      rescue Orders::SoldOut
        nil
      end

      # How many are left, or nil where there is no limit.
      def left_of(link) = PaymentLinks.remaining(on_sale(link))

      # Puts more on sale once there are fewer than this many.
      def keep_on_sale(link, few)
        row = on_sale(link)
        return if (PaymentLinks.remaining(row) || few) >= few

        PaymentLinks.update(db, merchant_id: row[:merchant_id], id: row[:id], quantity: row[:taken] + few)
      end

      private

      def on_sale(link) = PaymentLinks.find_by_code!(db, world.link(link).fetch("code"))
    end
  end
end
