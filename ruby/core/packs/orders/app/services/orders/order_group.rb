# frozen_string_literal: true

require "securerandom"

module Orders
  # Creates the orders that are asked for at about the same time in one
  # transaction. It writes what Orders.create_within writes for each. Only
  # plain ones, made with an amount at a shop that charges no tax, so that
  # there are no lines to work out; the answer for any other is ALONE.
  class OrderGroup
    ALONE = :alone
    COLUMNS = { id: "UUID", merchant_id: "UUID", intent: "STRING", amount: "INT8", currency: "STRING",
                merchant_reference: "STRING", return_url: "STRING", created_at: "TIMESTAMPTZ" }.freeze
    # The columns of a new, plain order that the database fills in, as it does.
    FILLED = { status: "CREATED", discount_amount: 0, prepaid_amount: 0 }.freeze
    ITS_OWN = [InvalidRequest, Merchants::NotFound, Merchants::InvalidRequest, Onboarding::NotEligible].freeze
    BULK = Jwallet::Shared::Bulk
    private_constant :BULK, :COLUMNS, :FILLED, :ITS_OWN

    Request = Data.define(:actor, :key, :params, :merchant_id, :intent, :amount, :merchant_reference, :return_url,
                          :traceparent) do
      def id = [actor, key]
    end

    # Returns what Orders.create returns, or ALONE.
    def self.create(db, **request)
      return ALONE unless Jwallet::Shared::GroupCommit.on? && Features.on?("shared_payments", request[:merchant_id])

      group = Jwallet::Shared::GroupCommit.for(:orders, db) { new(db).call(it) }
      Features.trying("shared_payments") do
        group.submit(Request.new(**request, traceparent: Jwallet::Shared::Outbox.traceparent))
      end
    end

    def initialize(db)
      @db = db
    end

    # Returns an answer for each request in order.
    def call(requests)
      asked = requests.uniq(&:id).select { takes?(it) }
      answers = Jwallet::Shared::GroupCommit.in_halves(asked, name: :orders) do |some|
        Jwallet::Shared::Db.transaction(@db) { create(some) }
      end
      requests.map { |request| answers.fetch(request, ALONE) }
    end

    private

    def takes?(request)
      Idempotency::Batch.takes?(request) && Jwallet::Shared::Ids.uuid?(request.merchant_id) &&
        [request.merchant_reference, request.return_url].none? { it.include?("\0") }
    end

    def create(requests)
      batch = Idempotency::Batch.new(@db, operation: "orders.create", requests:, refusals: {}, errors: ITS_OWN)
      found = BULK.read(@db, settled: batch.reading, merchants: Merchants.lock_payable_all(@db, requests.map(&:merchant_id)),
                             now: BULK::Reading.of("SELECT now() AS now") { it.first[:now] })
      batch.replay(found[:settled])
      rows = {}
      batch.open.each do |request|
        merchant = found[:merchants][request.merchant_id]
        taxed = merchant.is_a?(Hash) && merchant[:tax_rate_id]
        next batch.leave(request, ALONE) if taxed || merchant.is_a?(Merchants::Elsewhere)

        batch.answer(request) do
          raise Merchants::NotFound, "merchant #{request.merchant_id} not found" unless merchant
          raise merchant if merchant.is_a?(Exception)

          Orders.to_h(rows[request] = row(request, found[:now]))
        end
      end
      write(batch, rows)
      batch.answers
    end

    def row(request, now)
      { id: Jwallet::Shared::Ids.fresh, **request.to_h.slice(:merchant_id, :intent, :merchant_reference, :return_url),
        amount: request.amount.amount_minor, currency: request.amount.currency, created_at: now, **FILLED }
    end

    def write(batch, rows)
      return if rows.empty?

      orders = rows.values.map { |row| [*row.values_at(*COLUMNS.keys.first(7)), row[:created_at].utc.iso8601(6)] }
      events = rows.map { |request, row| { **Orders.event("order.created", row), traceparent: request.traceparent } }
      BULK.run_together(@db, [BULK.insert_sql(@db, TABLE, COLUMNS, orders), Jwallet::Shared::Outbox.insert_all_sql(@db, events),
                              batch.settle_sql])
    end
  end
end
