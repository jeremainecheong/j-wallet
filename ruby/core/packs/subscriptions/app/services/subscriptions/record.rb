# frozen_string_literal: true

require "securerandom"

module Subscriptions
  # Reads and writes one subscription inside a transaction. Always locks the
  # order being paid first, because a payment's outcome arrives holding it.
  class Record
    attr_reader :row, :plan, :charge

    # What it moves to at the end of the period, if anything.
    attr_reader :next_plan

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
      @next_plan = db[PLANS].where(id: row[:next_plan_id]).first if row[:next_plan_id]
      @charge = db[CHARGES].where(subscription_id: row[:id], status: "OPEN").first
    end

    # A card payment is with the bank; its outcome decides what comes next.
    def in_flight? = !charge.nil? && row[:due_at].nil?
    def status = row[:status]

    # The plan the next payment is for.
    def upcoming = next_plan || plan

    # The payment being collected is for another plan than the buyer is on.
    def switching? = !charge.nil? && !charge[:plan_id].nil? && charge[:plan_id] != row[:plan_id]

    # Whether the buyer has asked their bank for any of the money back.
    def disputed?
      # Ids and a status, so the database reads only these payments. Reading
      # them all would make this wait for everybody else's.
      orders = @db[CHARGES].where(subscription_id: row[:id], status: "PAID").select_map(:order_id)
      !Disputes.refund_blocker(@db, @db[Payments::TABLE].where(order_id: orders, status: "SUCCEEDED").select_map(:id)).nil?
    end

    # Changes the row, and works out when it is next due unless told.
    def update(**changes)
      changed = row.merge(changes)
      @plan = @db[PLANS].where(id: changes[:plan_id]).first if changes.key?(:plan_id)
      @next_plan = changes[:next_plan_id] && @db[PLANS].where(id: changes[:next_plan_id]).first if changes.key?(:next_plan_id)
      changes[:due_at] = Schedule.due_at(changed, plan) unless changes.key?(:due_at)
      @row = @db[TABLE].where(id: row[:id]).returning.update(set_aside_at: nil, **changes).first
    end

    # A payment is on its way.
    def wait! = update(due_at: nil)

    def open_charge(number:, bounds:, plan:, order_for:, **values)
      id = SecureRandom.uuid
      order = order_for.call(id)
      @charge = @db[CHARGES].returning.insert(id:, subscription_id: row[:id], merchant_id: row[:merchant_id], number:,
                                              plan_id: plan[:id], period_start: bounds[0], period_end: bounds[1],
                                              amount: order[:amount], currency: order[:currency], order_id: order[:id],
                                              **values).first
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
             resumes_at: nil, next_plan_id: nil, due_at: nil)
      return if reason == "first_payment_failed"

      News.event(@db, "canceled", self)
      News.email(@db, "ended", self, row[:id], reason:)
    end
  end
end
