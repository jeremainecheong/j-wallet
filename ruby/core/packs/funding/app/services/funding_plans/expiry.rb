# frozen_string_literal: true

module FundingPlans
  # Ends plans that were approved but never executed: the checkout crashed or
  # lost core between the two calls. Until then the order is APPROVED with
  # nothing running, which no other payment path accepts.
  #
  # Each plan is its own transaction and takes the same locks, in the same
  # order, as Execution (order, then plan), so an execution racing the expiry
  # either runs first and is left alone, or finds no approved plan.
  class Expiry
    MIN_AGE = 60

    def initialize(db)
      @db = db
    end

    def call(older_than:, limit:)
      raise InvalidRequest, "older_than must be at least #{MIN_AGE} seconds" unless older_than.to_i >= MIN_AGE

      stale(older_than.to_i, limit).count { |plan| expire(plan) }
    end

    private

    def stale(age, limit)
      @db[TABLE].where(status: "APPROVED")
                .where { approved_at < Sequel.lit("now() - ?::INTERVAL", "#{age} seconds") }
                .order(:approved_at).limit(limit).select(:id, :order_id).all
    end

    def expire(plan)
      Jwallet::Shared::Db.transaction(@db) do
        Orders.lock!(@db, plan[:order_id])
        next false unless @db[TABLE].where(id: plan[:id], status: "APPROVED").for_update.first

        @db[TABLE].where(id: plan[:id]).update(status: "FAILED", failure_code: "expired", completed_at: Sequel::CURRENT_TIMESTAMP)
        Orders.reopen!(@db, plan[:order_id])
        true
      end
    end
  end
end
