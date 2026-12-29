# frozen_string_literal: true

module Subscriptions
  # Does what is due: reminds, renews, tries again, resumes, pauses and ends.
  # Each subscription is taken in its own transaction with its row locked and
  # looked at again, so passes that overlap, or are repeated after a lost
  # answer, do each thing once.
  class Run
    # How long to keep trying while the shop itself cannot take payments.
    PATIENCE = 14 * Periods::DAY
    SET_ASIDE = 60 * 60

    def initialize(db, now:)
      @db = db
      @now = now
      @set_aside = {}
    end

    # lane of lanes splits the work between callers running side by side. By
    # shop, because every renewal writes its shop's balance: two lanes on one
    # shop would only wait for each other.
    # Returns how many were due, the card payments to run, and what could not
    # be handled, as {id => error}.
    def call(limit: 100, lane: 0, lanes: 1)
      due = @db[TABLE].where(Sequel[:due_at] <= @now).order(:due_at).limit(limit)
      due = due.where(Sequel.lit("mod(fnv32(merchant_id::BYTES), ?) = ?", lanes, lane)) if lanes > 1
      ids = due.select_map(:id)
      attempts = ids.filter_map { |id| isolated(id) { step(id) } }
      { due: ids.length, attempts:, set_aside: @set_aside }
    end

    private

    # One that cannot be handled must not hold up everybody behind it: it goes
    # to the back of the line.
    def isolated(id, &)
      Jwallet::Shared::Db.transaction(@db, &)
    rescue Jwallet::Shared::Db::RetriesExhausted
      # A busy moment at this shop. Still due, so the next pass has it.
      nil
    rescue StandardError => e
      @db[TABLE].where(id:).exclude(due_at: nil).update(due_at: @now + SET_ASIDE, set_aside_at: @now)
      @set_aside[id] = e
      nil
    end

    # Returns the card payment to run, if this started one.
    def step(id)
      record = Record.lock!(@db, id)
      return if record.row[:due_at].nil? || record.row[:due_at] > @now

      return end_with_plan(record) if record.plan[:status] == "ENDED" && !record.row[:ends]

      case record.status
      when "PAST_DUE" then again(record)
      when "PAUSED" then ahead?(record) ? remind(record) : renew(record, restart: true)
      when "TRIALING", "ACTIVE" then ahead?(record) ? remind(record) : turn(record)
      end
    end

    # Its people keep what they paid for, and hear about it now.
    def end_with_plan(record)
      Changes.new(@db, now: @now).cancel_record(record, by: "SHOP")
      nil
    end

    def ahead?(record) = Schedule.turning_point(record.row) > @now

    # The paid or free period is over.
    def turn(record)
      row = record.row
      return finish(record, by: row[:stopped_by], reason: "requested") if row[:ends]
      return rest(record) if row[:pauses]

      renew(record)
    end

    def rest(record)
      record.update(status: "PAUSED", pauses: false)
      News.event(@db, "updated", record)
      nil
    end

    def renew(record, restart: false)
      return finish(record, by: "JWALLET", reason: "disputed") if disputed?(record)
      return postpone(record) unless shop_open?(record)

      bill = Bill.new(@db, now: @now)
      bill.open(record, number: bill.next_number(record), restart:)
      collect(record)
    end

    def again(record)
      return finish(record, by: "JWALLET", reason: "payment_failed") if record.charge[:next_try_at].nil?
      return postpone(record) unless shop_open?(record)

      Bill.new(@db, now: @now).try_again(record)
      collect(record)
    end

    def collect(record)
      result = Collect.new(@db).call(record, with_buyer: false)
      return result unless result.is_a?(Collect::Refusal)

      Outcomes.refuse(@db, record, code: result.code)
      nil
    end

    # Not the buyer's fault, so nothing is held against them.
    def postpone(record)
      since = Schedule.turning_point(record.row)
      return finish(record, by: "JWALLET", reason: "shop_unavailable") if @now > since + PATIENCE

      record.update(due_at: @now + Periods::DAY)
      nil
    end

    def finish(record, by:, reason:)
      record.cancel(by:, reason:, at: @now)
      nil
    end

    def remind(record)
      row = record.row
      at = Schedule.turning_point(row)
      record.update(reminded_for: at)
      if Schedule.quiet?(row, record.plan)
        balance = Wallet.open_with_balance(@db, owner_id: row[:buyer_id],
                                                currency: record.plan[:currency])[:available].amount_minor
        News.email(@db, "balance_low", record, "#{row[:id]}/#{at.to_i}", at:, balance_minor: balance) if
          balance < record.plan[:amount]
      else
        News.email(@db, "reminder", record, "#{row[:id]}/#{at.to_i}", at:, after: row[:status])
      end
      nil
    end

    def disputed?(record)
      # Ids and a status, so the database reads only these payments. Reading
      # them all would make this wait for everybody else's.
      orders = @db[CHARGES].where(subscription_id: record.row[:id], status: "PAID").select_map(:order_id)
      Disputes.refund_blocker(@db, @db[Payments::TABLE].where(order_id: orders, status: "SUCCEEDED").select_map(:id))
    end

    def shop_open?(record)
      Merchants.lock_payable!(@db, record.row[:merchant_id])
    rescue Merchants::InvalidRequest, Onboarding::NotEligible
      false
    end
  end
end
