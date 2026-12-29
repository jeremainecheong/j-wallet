# frozen_string_literal: true

require "securerandom"

module Subscriptions
  # Reads and writes one subscription inside a transaction. Always locks the
  # order being paid first, because a payment's outcome arrives holding it.
  class Record
    attr_reader :row, :plan, :charge

    def self.lock!(db, id)
      Jwallet::Shared::Db.require_transaction!(db)
      order_id = db[CHARGES].where(subscription_id: id, status: "OPEN").get(:order_id)
      Orders.lock!(db, order_id) if order_id
      row = db[TABLE].where(id:).for_update.first or raise NotFound, "subscription #{id} not found"
      new(db, row)
    end

    def initialize(db, row)
      @db = db
      @row = row
      @plan = db[PLANS].where(id: row[:plan_id]).first
      @charge = db[CHARGES].where(subscription_id: row[:id], status: "OPEN").first
    end

    # A card payment is with the bank; its outcome decides what comes next.
    def in_flight? = !charge.nil? && row[:due_at].nil?
    def status = row[:status]

    # Changes the row, and works out when it is next due unless told.
    def update(**changes)
      changed = row.merge(changes)
      changes[:due_at] = Schedule.due_at(changed, plan) unless changes.key?(:due_at)
      @row = @db[TABLE].where(id: row[:id]).returning.update(set_aside_at: nil, **changes).first
    end

    # A payment is on its way.
    def wait! = update(due_at: nil)

    def open_charge(number:, bounds:, order_for:, **values)
      id = SecureRandom.uuid
      order = order_for.call(id)
      @charge = @db[CHARGES].returning.insert(id:, subscription_id: row[:id], merchant_id: row[:merchant_id], number:,
                                              period_start: bounds[0], period_end: bounds[1], amount: order[:amount],
                                              currency: order[:currency], order_id: order[:id], **values).first
    end

    def update_charge(**changes)
      changed = @db[CHARGES].where(id: charge[:id]).returning.update(changes).first
      @charge = changed[:status] == "OPEN" ? changed : nil
    end

    # Gives up on the charge being collected, so nobody can pay it later.
    def drop_charge
      return unless charge

      order_id = charge[:order_id]
      update_charge(status: "FAILED", next_try_at: nil)
      Orders.void!(@db, order_id, reason: "subscription")
    end

    # The end. Nothing more is charged and nothing is owed.
    def cancel(by:, reason:, at: Time.now)
      drop_charge
      update(status: "CANCELED", canceled_at: at, cancel_reason: reason, stopped_by: by, ends: false, pauses: false,
             resumes_at: nil, due_at: nil)
      return if reason == "first_payment_failed"

      News.event(@db, "canceled", self)
      News.email(@db, "ended", self, row[:id], reason:)
    end
  end
end
