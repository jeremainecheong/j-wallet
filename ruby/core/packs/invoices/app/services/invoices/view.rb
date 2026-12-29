# frozen_string_literal: true

require "json"

module Invoices
  # Reading invoices. Rows carry two things besides their columns, which
  # Invoices.status needs: order_status (of the order that could be paid now)
  # and today (the date where the shop is).
  module View
    TODAY = Sequel.lit("(now() AT TIME ZONE m.time_zone)::DATE")
    # A payment's method, as shops know it.
    METHODS = { "WALLET" => "BALANCE" }.freeze
    REASONS = {
      "invoice_already_sent" => "this was already sent, so it can no longer be changed",
      "invoice_not_sent" => "this has not been sent yet",
      "invoice_paid" => "this invoice is already paid", "invoice_paying" => "a payment for this invoice is under way",
      "invoice_cancelled" => "this was cancelled", "invoice_accepted" => "this quote was accepted",
      "invoice_declined" => "this quote was declined", "invoice_expired" => "this quote is no longer open"
    }.freeze

    module_function

    def find!(db, merchant_id:, id:)
      with_payments(db, one!(db, { merchant_id:, id: }))
    end

    def find_by_code!(db, code)
      row = one!(db, { code: code.to_s.downcase })
      raise NotFound, "invoice #{code} not found" if row[:sent_at].nil?

      with_payments(db, row)
    end

    # The invoice and the order that could be paid for it, both held until
    # commit. The order comes first, as when it is paid. Reading order_id
    # before the lock is safe: if it changes in between, the transaction is
    # not serializable and runs again.
    def lock!(db, **which)
      Jwallet::Shared::Db.require_transaction!(db)
      raise NotFound, "invoice not found" unless which.slice(:id, :merchant_id).values.all? { Jwallet::Shared::Ids.uuid?(it) }

      order_id = db[TABLE].where(**which).get(:order_id)
      Orders.lock!(db, order_id) if order_id
      db[TABLE].where(**which).for_update.get(:id)
      one!(db, which)
    end

    def list(db, merchant_id:, kind:, filter:, search:, limit:, starting_after:)
      limit = 20 if limit.to_i.zero?
      raise InvalidRequest, "limit must be between 1 and 100" unless limit.between?(1, 100)
      raise InvalidRequest, "status must be one of #{FILTERS.join(', ')}" unless FILTERS.include?(filter)

      merchant = Merchants.find!(db, merchant_id)
      scope = filtered(rows(db).where(col(:merchant_id) => merchant[:id], col(:kind) => kind), filter)
      scope = scope.where(matching(search.strip)) unless search.to_s.strip.empty?
      scope = after(scope, one!(db, { merchant_id:, id: starting_after })) unless starting_after.to_s.empty?
      page(db, scope, limit)
    end

    def page(db, scope, limit)
      found = scope.reverse(col(:created_at), col(:id)).limit(limit + 1).all
      [with_refunds(db, found.first(limit).map { parse(it) }), found.length > limit]
    end

    def summary(db, merchant_id:)
      merchant = Merchants.find!(db, merchant_id)
      owed = Sequel.lit("i.total - i.paid - i.paid_elsewhere")
      open = filtered(rows(db).where(col(:merchant_id) => merchant[:id], col(:kind) => "INVOICE"), "unpaid")
      late = Sequel.lit("i.due_on < (now() AT TIME ZONE m.time_zone)::DATE")
      totals = open.select(Sequel.function(:count).*.as(:unpaid), Sequel.function(:sum, owed).as(:unpaid_amount),
                           Sequel.function(:count).*.filter(late).as(:overdue),
                           Sequel.function(:sum, owed).filter(late).as(:overdue_amount)).first
      { unpaid: { count: totals[:unpaid], amount: totals[:unpaid_amount].to_i },
        overdue: { count: totals[:overdue], amount: totals[:overdue_amount].to_i },
        collected: collected(db, merchant[:id]) }
    end

    def refuse!(row, code)
      raise Refused.new(REASONS.fetch(code) { "this #{row[:kind].downcase} is #{Invoices.status(row).downcase}" }, code:)
    end

    # Paid orders of one invoice, oldest first, with what went back and how each was paid.
    def orders(db, invoice_id)
      paid = db[Orders::TABLE].where(invoice_id:, status: "COMPLETED").order(:completed_at, :id).all
      ids = paid.map { it[:id] }
      methods = Payments.methods_by_order(db, ids)
      refunded = Refunds.totals_by_order(db, ids)
      paid.map do |order|
        used = methods.fetch(order[:id], [])
        { id: order[:id], amount: order[:amount], at: order[:completed_at], refunded: refunded.fetch(order[:id], 0),
          method: used.size > 1 ? "SPLIT" : METHODS.fetch(used.first, used.first) }
      end
    end

    # --- private ---

    def col(name) = Sequel[:i][name]

    def rows(db)
      db[TABLE.as(:i)].join(Merchants::TABLE.as(:m), { id: col(:merchant_id) })
                      .left_join(Orders::TABLE.as(:o), { id: col(:order_id) })
                      .select_all(:i).select_append(Sequel[:o][:status].as(:order_status), Sequel.as(TODAY, :today))
    end

    def one!(db, which)
      known = which.slice(:id, :merchant_id).values.all? { Jwallet::Shared::Ids.uuid?(it) }
      row = rows(db).where(which.transform_keys { col(it) }).first if known
      row ? parse(row) : raise(NotFound, "invoice not found")
    end

    def filtered(scope, filter)
      sent = scope.exclude(col(:sent_at) => nil)
      case filter
      when "draft" then scope.where(col(:sent_at) => nil)
      when "unpaid" then sent.where(col(:paid_at) => nil, col(:cancelled_at) => nil, col(:answer) => nil)
      when "overdue" then filtered(scope, "unpaid").where(col(:due_on) < TODAY)
      when "paid" then sent.where(col(:cancelled_at) => nil).where(Sequel.|({ col(:answer) => "ACCEPTED" },
                                                                            Sequel.~(col(:paid_at) => nil)))
      when "cancelled" then sent.exclude(col(:cancelled_at) => nil)
      else scope
      end
    end

    def after(scope, cursor)
      scope.where(Sequel.lit("(i.created_at, i.id) < (?, ?)", cursor[:created_at], cursor[:id]))
    end

    def matching(text)
      like = "%#{text.gsub(/[\\%_]/) { "\\#{it}" }}%"
      %i[customer_name customer_email number].map { col(it).ilike(like) }.reduce(:|)
    end

    # What came in over the last 30 days, through jwallet and by hand.
    COLLECTED = <<~SQL
      SELECT count(*) AS count, COALESCE(sum(amount), 0)::INT8 AS amount FROM (
        SELECT amount FROM orders.orders
         WHERE merchant_id = :merchant_id AND invoice_id IS NOT NULL AND status = 'COMPLETED'
           AND completed_at > now() - INTERVAL '30 days'
        UNION ALL
        SELECT e.amount FROM orders.invoice_payments_elsewhere AS e JOIN orders.invoices AS i ON i.id = e.invoice_id
         WHERE i.merchant_id = :merchant_id AND e.removed_at IS NULL AND e.created_at > now() - INTERVAL '30 days')
    SQL

    def collected(db, merchant_id) = db.fetch(COLLECTED, merchant_id:).first

    def with_payments(db, row)
      return row.merge(orders: [], elsewhere: [], refunded: 0) if row[:kind] == "QUOTE"

      orders = orders(db, row[:id])
      row.merge(orders:, elsewhere: Elsewhere.of_invoice(db, row[:id]), refunded: orders.sum { it[:refunded] })
    end

    # For a page of invoices: one statement for all of them.
    def with_refunds(db, rows)
      paid = rows.select { it[:paid].positive? }.map { it[:id] }
      orders = paid.empty? ? {} : db[Orders::TABLE].where(invoice_id: paid, status: "COMPLETED").select_hash(:id, :invoice_id)
      back = Hash.new(0)
      Refunds.totals_by_order(db, orders.keys).each { |order_id, amount| back[orders[order_id]] += amount }
      rows.map { it.merge(refunded: back[it[:id]], orders: [], elsewhere: []) }
    end

    def parse(row)
      row.merge(%i[lines taxes].to_h do |name|
        [name, row[name].is_a?(String) ? JSON.parse(row[name]) : row[name].map(&:to_h)]
      end)
    end
    private_class_method :col, :rows, :one!, :filtered, :page, :after, :matching, :collected, :with_payments, :with_refunds,
                         :parse
  end
end
