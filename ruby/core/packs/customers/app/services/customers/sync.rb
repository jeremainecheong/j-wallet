# frozen_string_literal: true

module Customers
  # Brings a shop's visits and customers up to date with its orders, refunds
  # and lost disputes since the last time. Each changed order is worked out
  # again from the payments, so doing it twice changes nothing. A renewal of a
  # subscription is spending but no visit: nobody came in. So is buying prepaid
  # money; using it is a visit that spends nothing more.
  #
  # The orders are read a moment in the past (AS OF SYSTEM TIME), so this never
  # makes a payment wait or start over, however busy the shop.
  class Sync
    # Orders a step takes, and how long one call may go on. A shop's first look
    # may need several calls; the sweep continues.
    STEP = 2_000
    SECONDS = 2.0
    # A transaction that began before the last look may have committed after it.
    OVERLAP = 60
    # A page read twice in a moment is not worked out twice.
    FRESH = 3

    # What an order's shop kept of it, and whose order it was. A guest's order has no buyer.
    CHANGED_SQL = <<~SQL
      WITH changed AS (
        SELECT id FROM orders.orders WHERE merchant_id = :merchant_id AND completed_at > :from AND completed_at <= :to
        UNION
        SELECT order_id FROM payments.refunds
         WHERE merchant_id = :merchant_id AND COALESCE(completed_at, created_at) > :from AND COALESCE(completed_at, created_at) <= :to
        UNION
        SELECT p.order_id FROM cases.disputes d JOIN payments.payments p ON p.id = d.payment_id
         WHERE d.merchant_id = :merchant_id AND d.updated_at > :from AND d.updated_at <= :to
      ), paid AS (
        SELECT p.order_id, sum(p.amount)::INT8 AS price, sum(IF(p.method = 'PREPAID', 0, p.amount - p.reward_amount))::INT8 AS paid,
               min(COALESCE(w.owner_id, a.buyer_id, p.buyer_id)::STRING)::UUID AS buyer_id
          FROM changed c
          JOIN payments.payments p ON p.order_id = c.id AND p.status = 'SUCCEEDED'
          LEFT JOIN wallet.wallets w ON w.id = p.wallet_id
          LEFT JOIN payments.payment_attempts a ON a.id = p.payment_attempt_id
         GROUP BY p.order_id
      ), refunded AS (
        SELECT r.order_id, sum(r.amount)::INT8 AS price, sum(IF(p.method = 'PREPAID', 0, r.amount - r.reward_amount))::INT8 AS money
          FROM changed c JOIN payments.refunds r ON r.order_id = c.id AND r.status IN ('PENDING', 'SUCCEEDED')
          JOIN payments.payments p ON p.id = r.payment_id
         GROUP BY r.order_id
      ), lost AS (
        SELECT p.order_id, sum(d.amount)::INT8 AS money
          FROM changed c JOIN payments.payments p ON p.order_id = c.id
          JOIN cases.disputes d ON d.payment_id = p.id AND d.status = 'LOST'
         GROUP BY p.order_id
      )
      SELECT o.id AS order_id, paid.buyer_id, o.completed_at AS at, o.currency, paid.paid,
             LEAST(paid.paid, COALESCE(refunded.money, 0) + COALESCE(lost.money, 0)) AS returned,
             COALESCE(refunded.price, 0) + COALESCE(lost.money, 0) < paid.price
               AND o.subscription_charge_id IS NULL AND o.prepaid_kind IS NULL AS kept
        FROM paid JOIN orders.orders o ON o.id = paid.order_id
        LEFT JOIN refunded ON refunded.order_id = o.id
        LEFT JOIN lost ON lost.order_id = o.id
        AS OF SYSTEM TIME '-5ms'
       WHERE paid.buyer_id IS NOT NULL AND o.completed_at IS NOT NULL
    SQL

    # The message each of these visits followed: the shop's last one before it.
    FOLLOWED_SQL = <<~SQL.freeze
      UPDATE customers.visits AS v SET message_id = (
        SELECT m.id FROM customers.messages m
         WHERE m.merchant_id = v.merchant_id AND m.buyer_id = v.buyer_id
           AND m.sent_at < v.at AND m.sent_at > v.at - INTERVAL '#{FOLLOW_DAYS} days'
         ORDER BY m.sent_at DESC LIMIT 1)
       WHERE v.order_id IN :order_ids
    SQL

    PEOPLE_SQL = <<~SQL
      INSERT INTO customers.customers (merchant_id, buyer_id, visits, spent, currency, first_visit_at, last_visit_at)
      SELECT v.merchant_id, v.buyer_id, count(*) FILTER (WHERE kept),
             COALESCE(sum(paid - returned) FILTER (WHERE v.currency = latest.currency), 0)::INT8, latest.currency,
             COALESCE(min(at) FILTER (WHERE kept), min(at)), COALESCE(max(at) FILTER (WHERE kept), max(at))
        FROM customers.visits v
        JOIN (SELECT DISTINCT ON (buyer_id) buyer_id, currency FROM customers.visits
               WHERE merchant_id = :merchant_id AND buyer_id IN :buyer_ids ORDER BY buyer_id, at DESC) AS latest
          ON latest.buyer_id = v.buyer_id
       WHERE v.merchant_id = :merchant_id AND v.buyer_id IN :buyer_ids
       GROUP BY v.merchant_id, v.buyer_id, latest.currency
      ON CONFLICT (merchant_id, buyer_id) DO UPDATE
        SET visits = excluded.visits, spent = excluded.spent, currency = excluded.currency,
            first_visit_at = excluded.first_visit_at, last_visit_at = excluded.last_visit_at
    SQL

    def initialize(db, merchant_id)
      @db = db
      @merchant_id = Merchants.find!(db, merchant_id)[:id]
    end

    # True once everything is counted, false when there is more to catch up on.
    def call
      @db[SHOPS].insert_conflict.insert(merchant_id: @merchant_id)
      stop_at = now + SECONDS
      # The row we just wrote can look locked for a moment after the commit, so from the second step on we wait for it.
      state = step(@db[SHOPS].skip_locked)
      state = step(@db[SHOPS]) while state == :more && now <= stop_at
      state == :done
    end

    private

    # Somebody else at work on the same shop leaves it to them.
    def step(shops)
      shop = @db[SHOPS].where(merchant_id: @merchant_id)
                       .select_append(Sequel.lit("now() - INTERVAL '5 milliseconds'").as(:now),
                                      Sequel.lit("synced_at > now() - INTERVAL '#{FRESH} seconds'").as(:fresh)).first
      return :done if shop[:fresh]

      from = shop[:synced_to] ? shop[:synced_to] - OVERLAP : Time.at(0)
      to = upto(shop[:synced_to] || Time.at(0), shop[:now])
      rows = @db.fetch(CHANGED_SQL, merchant_id: @merchant_id, from:, to:).all
      caught_up = to == shop[:now]
      Jwallet::Shared::Db.transaction(@db) do
        mine = shops.for_update.where(merchant_id: @merchant_id, synced_to: shop[:synced_to]).first
        next :done unless mine

        keep(rows)
        @db[SHOPS].where(merchant_id: @merchant_id).update(synced_to: to, synced_at: caught_up ? Sequel::CURRENT_TIMESTAMP : nil)
        caught_up ? :done : :more
      end
    end

    # The end of the step: now, or the time of the STEPth order from here.
    def upto(synced_to, now)
      paid = @db[Orders::TABLE].where(merchant_id: @merchant_id).exclude(completed_at: nil)
      paid.where { completed_at > synced_to }.order(:completed_at).offset(STEP).get(:completed_at) || now
    end

    def keep(rows)
      return if rows.empty?

      columns = %i[order_id merchant_id buyer_id at currency paid returned kept]
      same = %i[paid returned kept].to_h { [it, Sequel[:excluded][it]] }
      @db[VISITS].insert_conflict(target: :order_id, update: same)
                 .import(columns, rows.map { |row| row.merge(merchant_id: @merchant_id).values_at(*columns) }, slice: 1000)
      @db[FOLLOWED_SQL, { order_ids: rows.map { it[:order_id] } }].update
      @db[PEOPLE_SQL, { merchant_id: @merchant_id, buyer_ids: rows.map { it[:buyer_id] }.uniq }].insert
    end

    def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
