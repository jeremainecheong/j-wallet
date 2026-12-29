# frozen_string_literal: true

module Jwallet
  module Mailer
    class Notifications
      # What somebody who ordered ahead is told by the shop.
      module Pickups
        HANDLERS = {
          "store_order.ready" => :order_ready,
          "store_order.cancelled" => :order_cancelled
        }.freeze

        # The address is the store's own, else its location's.
        ORDER = <<~SQL
          SELECT p.id, p.code, p.number, p.stage, p.email, p.buyer_id, m.name AS merchant, s.pickup_note,
                 COALESCE(NULLIF(s.address, ''), l.address, '') AS address
            FROM orders.store_orders p
            JOIN onboarding.merchants m ON m.id = p.merchant_id
            LEFT JOIN orders.stores s ON s.merchant_id = p.merchant_id
            LEFT JOIN onboarding.locations l ON l.id = s.location_id
           WHERE p.id = ?
        SQL

        private

        # Staff may have taken it back in the meantime.
        def order_ready(payload, _at)
          order = store_order(payload)
          to_customer(order, "order_ready", **order.slice(:address, :pickup_note)) if order[:stage] == "READY"
        end

        def order_cancelled(payload, _at) = to_customer(store_order(payload), "order_cancelled")

        # An address they left for this order, else their account's.
        def to_customer(order, template, **more)
          data = { **order.slice(:merchant, :number, :code), **more }
          key = "#{template}/#{order[:id]}"
          return to_buyer(order[:buyer_id], template, key, **data) unless order[:email]

          owner = order[:buyer_id] && "buyer:#{order[:buyer_id]}"
          Queue.enqueue(@db, template:, to: order[:email], dedupe_key: key, owner:, data: { **data, guest: owner.nil? })
        end

        def store_order(payload) = @db.fetch(ORDER, payload.fetch("store_order_id")).first!
      end
    end
  end
end
