# frozen_string_literal: true

require "time"

module Jwallet
  module Mailer
    module Push
      # Turns an outbox event into the notifications it calls for, once per
      # event and device. As with emails, the event only names the record.
      class Notifications
        HOUR = 60 * 60
        # Shown later than this, it is no longer news. A shop only wants to hear of a sale while it is fresh.
        NEWS_FOR = Hash.new(24 * HOUR).merge("order.completed" => 4 * HOUR, "store_order.ready" => 4 * HOUR).freeze

        HANDLERS = {
          "wallet.transfer.completed" => :received,
          "wallet.request.created" => :asked,
          "wallet.request.reminded" => :reminded,
          "wallet.request.declined" => :declined,
          "wallet.schedule.short" => :planned_short,
          "wallet.schedule.missed" => :planned_missed,
          "refund.succeeded" => :refunded,
          "order.completed" => :sold,
          "store_order.ready" => :ready,
          "store_order.cancelled" => :order_cancelled,
          "payout.paid" => :paid_out,
          "payout.failed" => :payout_failed,
          "dispute.created" => :disputed,
          "dispute.closed" => :dispute_closed
        }.freeze

        # Who on a team hears about what: nobody learns from a notification what their role hides from them.
        ROLES = { "orders" => %w[OWNER ADMIN DEVELOPER SUPPORT VIEWER MANAGER CASHIER],
                  "sales" => %w[OWNER ADMIN DEVELOPER SUPPORT VIEWER], "payouts" => %w[OWNER ADMIN],
                  "disputes" => %w[OWNER ADMIN DEVELOPER SUPPORT] }.freeze

        REQUEST = <<~SQL
          SELECT r.id, r.requester_id, r.payer_email, r.amount AS amount_minor, r.currency, r.status, r.expires_at,
                 asker.email AS requester, payer.buyer_id AS payer_id, x.email IS NOT NULL AS blocked
            FROM wallet.money_requests r
            JOIN identity.buyer_accounts asker ON asker.buyer_id = r.requester_id
            LEFT JOIN identity.buyer_accounts payer ON payer.email = r.payer_email
            LEFT JOIN wallet.request_blocks x ON x.email = r.payer_email AND x.requester_id = r.requester_id
           WHERE r.id = ?
        SQL

        REFUND = <<~SQL
          SELECT m.name AS shop, p.method, COALESCE(w.owner_id, a.buyer_id, p.buyer_id) AS buyer_id
            FROM payments.payments p
            JOIN orders.orders o ON o.id = p.order_id
            JOIN onboarding.merchants m ON m.id = o.merchant_id
            LEFT JOIN payments.payment_attempts a ON a.id = p.payment_attempt_id
            LEFT JOIN wallet.wallets w ON w.id = p.wallet_id
           WHERE p.id = ? AND p.order_id = ?
        SQL

        REFUNDED_TO = { "WALLET" => "is back in your balance", "PREPAID" => "is back on your gift card" }.freeze

        PICKUP = <<~SQL
          SELECT p.id, p.code, p.number, p.stage, p.buyer_id, m.name AS merchant
            FROM orders.store_orders p JOIN onboarding.merchants m ON m.id = p.merchant_id
           WHERE p.id = ?
        SQL

        SHOP = <<~SQL
          SELECT m.name, m.mode, ms.user_id FROM onboarding.merchants m
            JOIN accounts.memberships ms ON ms.organisation_id = m.organisation_id
           WHERE m.id = ? AND ms.role IN ?
             AND (ms.location_ids IS NULL OR ms.location_ids @> to_jsonb(?::STRING))
        SQL

        def initialize(db, clock: -> { Time.now })
          @db = db
          @clock = clock
        end

        # event: the outbox row as published. Returns how many were queued.
        def call(event)
          type = event["event_type"]
          handler = HANDLERS[type] or return 0
          expires_at = Time.parse(event.fetch("created_at").to_s) + NEWS_FOR[type]
          return 0 if expires_at <= @clock.call

          payload = event.fetch("payload")
          payload = JSON.parse(payload) if payload.is_a?(String)
          Jwallet::Shared::Db.transaction(@db) { send(handler, payload, expires_at) || 0 }
        end

        private

        # Money that answers a request says so: that is what its asker is waiting for.
        def received(payload, expires_at)
          id = payload.fetch("transfer_id")
          answered = !@db[Sequel[:wallet][:money_requests]].where(transfer_id: id).empty?
          from = Contacts.buyer_email(@db, wallet_owner(payload.fetch("from_wallet_id"))) || "Someone"
          title = answered ? "Your request was paid" : "Money received"
          buyer(wallet_owner(payload.fetch("to_wallet_id")), answered ? "requests" : "transfers", "received/#{id}",
                path: "/wallet?view=activity", expires_at:,
                plain: { title:, body: "It is in your balance." },
                detailed: { title:, body: "#{money(payload)} from #{from}" })
        end

        def asked(payload, expires_at)
          ask(payload, expires_at, "Someone asked you for money", "asked/#{payload.fetch('request_id')}")
        end

        def reminded(payload, expires_at)
          ask(payload, expires_at, "A request is waiting for you",
              "reminded/#{payload.fetch('request_id')}/#{payload.fetch('reminder')}")
        end

        def ask(payload, expires_at, title, dedupe_key)
          request = request(payload)
          return if request.nil? || request[:status] != "OPEN" || request[:blocked] || request[:payer_id].nil?

          buyer(request[:payer_id], "requests", dedupe_key,
                path: "/requests/#{request[:id]}", tag: "request/#{request[:id]}",
                expires_at: [expires_at, request[:expires_at]].min,
                plain: { title:, body: "Open jwallet to see who, and to pay or decline." },
                detailed: { title: "#{request[:requester]} asks for #{money(request)}", body: "Tap to pay or decline." })
        end

        def declined(payload, expires_at)
          request = request(payload) or return
          buyer(request[:requester_id], "requests", "declined/#{request[:id]}",
                path: "/wallet?view=requests", expires_at:,
                plain: { title: "Your request was declined", body: "Open jwallet to see which." },
                detailed: { title: "Your request was declined", body: "#{request[:payer_email]} declined #{money(request)}." })
        end

        def planned_short(payload, expires_at)
          planned(payload, expires_at, "short", "A planned payment needs more money", "It is due within a day.")
        end

        def planned_missed(payload, expires_at)
          planned(payload, expires_at, "missed", "A planned payment did not go through", "Open jwallet to see why.")
        end

        def planned(payload, expires_at, event, title, body)
          buyer(wallet_owner(payload.fetch("wallet_id")), "transfers",
                "planned_#{event}/#{payload.fetch('schedule_id')}/#{payload.fetch('due_on')}",
                path: "/wallet?view=planned", expires_at:, plain: { title:, body: },
                detailed: { title:, body: "#{money(payload)}. #{body}" })
        end

        def refunded(payload, expires_at)
          refund = @db.fetch(REFUND, payload["payment_id"], payload.fetch("order_id")).first or return
          return unless refund[:buyer_id] # A guest has no device of ours.

          where = REFUNDED_TO.fetch(refund[:method], "is on its way to your card")

          buyer(refund[:buyer_id], "refunds", "refunded/#{payload.fetch('refund_id')}",
                path: "/wallet?view=activity", expires_at:,
                plain: { title: "A shop refunded you", body: "Open jwallet to see it." },
                detailed: { title: "Refund from #{refund[:shop]}", body: "#{money(payload)} #{where}." })
        end

        # One tag per shop: at a busy hour the newest sale replaces the last, instead of a pile of them.
        def sold(payload, expires_at)
          order = @db[Sequel[:orders][:orders]].where(id: payload.fetch("order").fetch("id"))
                                               .select(:id, :merchant_id, :amount, :currency, :location_id).first!
          ahead = @db[Sequel[:orders][:store_orders]].where(order_id: order[:id]).select(:id, :number, :lines).first
          return ordered(order, ahead, expires_at) if ahead

          team(order[:merchant_id], "sales", "sold/#{order[:id]}",
               path: "/dashboard/orders/#{order[:id]}", tag: "sales/#{order[:merchant_id]}", expires_at:) do |shop|
            [{ title: "New sale", body: shop },
             { title: "New sale: #{Format.money(order[:amount], order[:currency])}", body: shop }]
          end
        end

        # Something to make, so each one stays on the screen.
        def ordered(order, ahead, expires_at)
          team(order[:merchant_id], "orders", "ordered/#{ahead[:id]}",
               path: "/till/orders", location_id: order[:location_id], expires_at:) do |shop|
            title = "New online order #{ahead[:number]}"
            [{ title:, body: shop }, { title:, body: basket(ahead[:lines]) }]
          end
        end

        def basket(lines)
          lines = JSON.parse(lines) if lines.is_a?(String)
          lines.map { it["quantity"] == 1 ? it["name"] : "#{it['quantity']} #{it['name']}" }.join(", ")
        end

        def ready(payload, expires_at)
          pickup(payload, "ready", expires_at) do |order|
            next unless order[:stage] == "READY"

            [{ title: "Your order is ready", body: "Your number is #{order[:number]}." },
             { title: "Order #{order[:number]} is ready", body: "#{order[:merchant]} has it waiting for you." }]
          end
        end

        def order_cancelled(payload, expires_at)
          pickup(payload, "cancelled", expires_at) do |order|
            [{ title: "Your order was cancelled", body: "You get your money back." },
             { title: "Order #{order[:number]} was cancelled",
               body: "#{order[:merchant]} could not make it. You get your money back." }]
          end
        end

        def pickup(payload, event, expires_at)
          order = @db.fetch(PICKUP, payload.fetch("store_order_id")).first!
          plain, detailed = yield(order)
          return unless plain

          buyer(order[:buyer_id], "pickups", "#{event}/#{order[:id]}", path: "/o/#{order[:code]}", tag: "pickup/#{order[:id]}",
                                                                       expires_at:, plain:, detailed:)
        end

        def paid_out(payload, expires_at) = payout(payload, expires_at, "paid_out", "Your payout has arrived")
        def payout_failed(payload, expires_at) = payout(payload, expires_at, "payout_failed", "A payout did not go through")

        def payout(payload, expires_at, event, title)
          id = payload.fetch("payout_id")
          team(payload.fetch("merchant_id"), "payouts", "#{event}/#{id}", path: "/dashboard/payouts/#{id}", expires_at:) do |shop|
            [{ title:, body: shop }, { title:, body: "#{money(payload)}, #{shop}" }]
          end
        end

        def disputed(payload, expires_at) = dispute(payload, expires_at, "disputed", "A customer disputed a payment")
        def dispute_closed(payload, expires_at) = dispute(payload, expires_at, "dispute_closed", "A dispute was closed")

        def dispute(payload, expires_at, event, title)
          id = payload.fetch("dispute_id")
          team(payload.fetch("merchant_id"), "disputes", "#{event}/#{id}",
               path: "/dashboard/disputes/#{id}", expires_at:) do |shop|
            [{ title:, body: shop }, { title:, body: "#{money(payload)}, #{shop}" }]
          end
        end

        def buyer(id, category, dedupe_key, **) = id && Queue.enqueue(@db, owners: ["buyer:#{id}"], category:, dedupe_key:, **)

        # Yields the shop's name, saying so when no real money moved, for [plain, detailed].
        # location_id: where it happened, for those who are kept to some locations.
        def team(merchant_id, category, dedupe_key, location_id: nil, **)
          people = @db.fetch(SHOP, merchant_id, ROLES.fetch(category), location_id).all
          return if people.empty?

          shop = people.first
          plain, detailed = yield(shop[:mode] == "TEST" ? "#{shop[:name]}, test mode" : shop[:name])
          Queue.enqueue(@db, owners: people.map { "user:#{it[:user_id]}" }, category:, dedupe_key:, plain:, detailed:, **)
        end

        def request(payload) = @db.fetch(REQUEST, payload.fetch("request_id")).first
        def wallet_owner(wallet_id) = @db[Sequel[:wallet][:wallets]].where(id: wallet_id).get(:owner_id)
        def money(record) = Format.money(*record.transform_keys(&:to_sym).values_at(:amount_minor, :currency))
      end
    end
  end
end
