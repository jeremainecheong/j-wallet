# frozen_string_literal: true

module Jwallet
  module Demo
    # The sale a visitor follows from the customer to the shop to the back office: an unpaid order at the visitor's own shop,
    # for the visitor to pay as Ines, and afterwards the number it has in the books.
    class Follow
      SHOP = "fern-and-field"
      ITEM = ["Stoneware vase", 2850].freeze
      # An order costs next to nothing, but in a shared demo nobody needs hundreds.
      VISITOR = { holds: 6, every: 30 }.freeze

      def initialize(actions:, shared: Demo.shared?)
        @actions = actions
        @visitors = TokenBucket.new(**VISITOR) if shared
      end

      # The order to pay, or the seconds to wait for one.
      def start(visitor:)
        wait = @visitors&.take(visitor).to_i
        return wait if wait.positive?

        { "order_id" => @actions.order(Catalog.shop(SHOP), *ITEM) }
      end

      # { "paid" => true, "payment_id" => ... }, or nil for an order that is not this shop's.
      def look(order_id)
        order = Orders.find!(@actions.db, order_id)
        return unless order[:merchant_id] == @actions.world.shop(SHOP).fetch("merchant_id")

        # A reward is a payment of its own, by the shop. The one to follow is the customer's.
        paid = @actions.db[Payments::TABLE].where(order_id:, status: "SUCCEEDED").select_map(%i[id method])
        id = paid.min_by { |_, method| method == "REWARD" ? 1 : 0 }&.first
        { "paid" => order[:status] == "COMPLETED" && !id.nil?, "payment_id" => id }
      rescue Orders::NotFound
        nil
      end
    end
  end
end
