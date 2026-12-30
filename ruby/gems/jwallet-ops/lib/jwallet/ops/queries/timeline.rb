# frozen_string_literal: true

require "base64"
require "time"

module Jwallet
  module Ops
    module Queries
      # Everything that happened to one buyer or shop, newest first.
      #
      # Each source reads only its newest rows before the cursor, by index, so
      # a page costs about the same for a customer with ten payments as for
      # one with a hundred thousand. Names of shops, order numbers and who paid
      # are then looked up for the rows on the page only.
      class Timeline
        MAX_LIMIT = 100
        KINDS = %w[buyer merchant].freeze
        Page = Data.define(:events, :next_cursor)

        # Sorts after every real row, so the first page starts at the newest.
        NEWEST = ["9999-12-31T00:00:00Z", "ffffffff-ffff-ffff-ffff-ffffffffffff"].freeze
        COLUMNS = %i[id at amount reward currency status order_id person_id reason note actor_id].freeze

        # One kind of thing that happens. from: the rows of one customer.
        # columns: SQL for the COLUMNS it has besides at and id.
        Source = Data.define(:type, :group, :from, :at, :id, :columns) do
          def self.of(type, group, from, at:, id:, **columns) = new(type:, group:, from:, at:, id:, columns:)

          def sql
            blank = { amount: "NULL::INT8", reward: "NULL::INT8", order_id: "NULL::UUID", person_id: "NULL::UUID" }
            selected = (COLUMNS - %i[id at]).map { "#{columns[it] || blank[it] || 'NULL::STRING'} AS #{it}" }
            <<~SQL
              SELECT '#{type}' AS type, #{id} AS id, #{at} AS at, #{selected.join(', ')} FROM #{from}
                 AND (#{at}, #{id}) < (:before_at::TIMESTAMPTZ, :before_id::UUID)
               ORDER BY #{at} DESC, #{id} DESC LIMIT :limit
            SQL
          end
        end

        MONEY = ->(row) { { amount: "#{row}.amount", currency: "#{row}.currency" } }

        # The money that moved, and the part a shop's reward covered instead.
        AFTER_REWARD = lambda do |row|
          { amount: "#{row}.amount - #{row}.reward_amount", reward: "NULLIF(#{row}.reward_amount, 0)",
            currency: "#{row}.currency" }
        end

        STOPS = lambda do |table, owner|
          [%w[stopped created_at created_by], %w[allowed lifted_at lifted_by]].map do |type, at, by|
            from = "#{table} AS s WHERE s.#{owner} = :id AND s.#{at} IS NOT NULL"
            Source.of(type, "account", from, at: "s.#{at}", id: "s.id", status: "s.product", reason: "s.reason", note: "s.note",
                                             actor_id: "s.#{by}")
          end
        end

        REFUND = { at: "r.created_at", id: "r.id", status: "r.status", order_id: "r.order_id", reason: "r.reason",
                   **AFTER_REWARD["r"] }.freeze
        DISPUTE = { at: "d.opened_at", id: "d.id", status: "COALESCE(d.disposition, d.status)", reason: "d.reason",
                    **MONEY["d"] }.freeze

        # Read only for a buyer who has a wallet; :wallets is never empty.
        WALLET = [
          Source.of("wallet_payment", "payments", "payments.payments AS p WHERE p.wallet_id IN :wallets AND p.method = 'WALLET'",
                    at: "p.created_at", id: "p.id", status: "p.status", order_id: "p.order_id", **AFTER_REWARD["p"]),
          Source.of("topup", "payments", <<~SQL,
            wallet.topups AS t LEFT JOIN payments.payment_attempts AS a ON a.id = t.payment_attempt_id WHERE t.wallet_id IN :wallets
          SQL
                    at: "t.created_at", id: "t.id", status: "t.status", reason: "COALESCE(t.return_code, a.failure_code)",
                    **MONEY["t"]),
          Source.of("transfer_sent", "payments", <<~SQL, at: "t.created_at", id: "t.id", person_id: "w.owner_id", **MONEY["t"]),
            wallet.transfers AS t JOIN wallet.wallets AS w ON w.id = t.to_wallet_id WHERE t.from_wallet_id IN :wallets
          SQL
          Source.of("transfer_received", "payments",
                    <<~SQL, at: "t.created_at", id: "t.id", person_id: "w.owner_id", **MONEY["t"]),
                      wallet.transfers AS t JOIN wallet.wallets AS w ON w.id = t.from_wallet_id WHERE t.to_wallet_id IN :wallets
                    SQL
          Source.of("refund", "refunds", <<~SQL, **REFUND)
            payments.payments AS p JOIN payments.refunds AS r ON r.payment_id = p.id
             WHERE p.wallet_id IN :wallets AND p.method = 'WALLET'
          SQL
        ].freeze

        PAID_BY_CARD = <<~SQL
          payments.payment_attempts AS a JOIN payments.payments AS p ON p.payment_attempt_id = a.id AND p.payment_attempt_id IS NOT NULL
        SQL

        BUYER = [
          Source.of("card_payment", "payments", "payments.payment_attempts AS a WHERE a.buyer_id = :id AND a.kind = 'ORDER'",
                    at: "a.created_at", id: "a.id", status: "a.status", order_id: "a.order_id", reason: "a.failure_code",
                    **MONEY["a"]),
          Source.of("refund", "refunds",
                    "#{PAID_BY_CARD} JOIN payments.refunds AS r ON r.payment_id = p.id WHERE a.buyer_id = :id", **REFUND),
          Source.of("dispute", "disputes",
                    "#{PAID_BY_CARD} JOIN cases.disputes AS d ON d.payment_id = p.id WHERE a.buyer_id = :id",
                    **DISPUTE, order_id: "p.order_id"),
          Source.of("identity_check", "account", "identity.verification_checks AS c WHERE c.buyer_id = :id",
                    at: "c.created_at", id: "c.id", status: "c.status", reason: "c.last_error_code"),
          *STOPS["identity.buyer_restrictions", "buyer_id"]
        ].freeze

        MERCHANT = [
          Source.of("order", "payments", "orders.orders AS o WHERE o.merchant_id = :id",
                    at: "o.created_at", id: "o.id", status: "o.status", order_id: "o.id", **MONEY["o"]),
          Source.of("refund", "refunds", "payments.refunds AS r WHERE r.merchant_id = :id", **REFUND),
          Source.of("dispute", "disputes", <<~SQL, **DISPUTE, order_id: "p.order_id"),
            cases.disputes AS d LEFT JOIN payments.payments AS p ON p.id = d.payment_id WHERE d.merchant_id = :id
          SQL
          Source.of("payout", "payouts", "funds.payouts AS o WHERE o.merchant_id = :id",
                    at: "o.created_at", id: "o.id", status: "o.status", reason: "o.failure_code", **MONEY["o"]),
          *STOPS["onboarding.restrictions", "merchant_id"]
        ].freeze
        GROUPS = (WALLET + BUYER + MERCHANT).map(&:group).uniq.freeze

        # Who paid each order, whoever got furthest first.
        BUYERS_SQL = <<~SQL
          SELECT p.order_id, w.owner_id AS buyer_id, 1 AS rank
            FROM payments.payments AS p JOIN wallet.wallets AS w ON w.id = p.wallet_id WHERE p.order_id IN :order_ids
          UNION SELECT order_id, buyer_id, CASE status WHEN 'CAPTURED' THEN 1 WHEN 'AUTHORIZED' THEN 2 ELSE 3 END
            FROM payments.payment_attempts WHERE order_id IN :order_ids AND buyer_id IS NOT NULL
           ORDER BY rank
        SQL

        def initialize(db)
          @db = db
        end

        # group: one of GROUPS, or nil for everything. Returns a Page.
        def call(kind:, id:, group: nil, cursor: nil, limit: 40)
          raise ArgumentError, "kind must be one of #{KINDS.join(', ')}" unless KINDS.include?(kind)
          return Page.new(events: [], next_cursor: nil) unless Uuid.valid?(id)

          limit = limit.clamp(1, MAX_LIMIT)
          before_at, before_id = cursor.to_s.empty? ? NEWEST : decode(cursor)
          rows = newest(kind, id.downcase, group, before_at:, before_id:, limit: limit + 1)
          page = rows.first(limit)
          Page.new(events: explain(kind, page), next_cursor: rows.size > limit ? encode(page.last) : nil)
        end

        private

        def newest(kind, id, group, limit:, **before)
          wallets = kind == "buyer" ? @db[Sequel[:wallet][:wallets]].where(owner_id: id).select_map(:id) : []
          sources = kind == "buyer" ? BUYER : MERCHANT
          sources += WALLET if wallets.any?
          sources = sources.select { it.group == group } if group
          rows = sources.flat_map { @db.fetch(it.sql, id:, wallets:, limit:, **before).all }
          rows.sort_by { [it[:at], it[:id]] }.reverse.first(limit)
        end

        def explain(kind, rows)
          order_ids = rows.filter_map { it[:order_id] }.uniq
          orders = order_ids.empty? ? {} : orders(order_ids)
          buyers = kind == "merchant" && order_ids.any? ? buyers(order_ids) : {}
          staff = rows.any? { it[:actor_id] } ? @db[Sequel[:audit][:staff_names]].select_hash(:id, :name) : {}
          rows.map do |row|
            order = orders.fetch(row[:order_id], {})
            shop = kind == "buyer" ? { merchant_id: order[:merchant_id], merchant_name: order[:name] } : {}
            row.merge(order_reference: order[:merchant_reference], actor_name: staff[row[:actor_id]],
                      person_id: row[:person_id] || buyers[row[:order_id]],
                      **shop)
          end
        end

        def orders(ids)
          @db.from(Sequel[:orders][:orders].as(:o))
             .left_join(Sequel[:onboarding][:shop_names].as(:shops), id: Sequel[:o][:merchant_id])
             .where(Sequel[:o][:id] => ids)
             .select(Sequel[:o][:id], :merchant_reference, :merchant_id, Sequel[:shops][:name]).to_hash(:id)
        end

        def buyers(order_ids)
          @db.fetch(BUYERS_SQL, order_ids:).all.reverse.to_h { [it[:order_id], it[:buyer_id]] }
        end

        def encode(row) = Base64.urlsafe_encode64("#{row[:at].utc.iso8601(6)}|#{row[:id]}", padding: false)

        def decode(cursor)
          at, id = Base64.urlsafe_decode64(cursor).split("|", 2)
          raise ArgumentError unless Uuid.valid?(id)

          [Time.iso8601(at).utc.iso8601(6), id]
        rescue ArgumentError
          raise ArgumentError, "cursor is not valid"
        end
      end
    end
  end
end
