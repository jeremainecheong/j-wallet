# frozen_string_literal: true

module Subscriptions
  # What a buyer or shop can change without paying. Repeating a change does
  # nothing more, so none of these needs an idempotency key.
  class Changes
    def initialize(db, now:)
      @db = db
      @now = now
    end

    # Ends it when what is paid for (or free) runs out, and at once when
    # nothing is: overdue or paused.
    def cancel(id, by:, at_once: false)
      change(id) { cancel_record(it, by:, at_once:) }
    end

    # The same in the caller's transaction.
    def cancel_record(record, by:, at_once: false)
      return if record.status == "CANCELED"
      raise Refused, "payment_under_way" if record.status == "JOINING"
      return stop(record, by) if record.in_flight? || !(at_once || %w[PAST_DUE PAUSED].include?(record.status))

      record.cancel(by:, reason: "requested", at: @now)
    end

    # Takes back an end or pause that has not happened yet, or lets a
    # subscription the shop paused go on.
    def keep(id, by:)
      change(id) do |record|
        row = record.row
        waiting = row[:ends] || row[:pauses]
        resuming = by == "SHOP" && record.status == "PAUSED"
        next stay(record, by) if %w[TRIALING ACTIVE].include?(record.status) && !waiting
        raise Refused, "not_now" unless (waiting || resuming) && record.plan[:status] != "ENDED"
        raise Refused, "not_theirs" unless row[:stopped_by] == by

        resuming ? record.update(resumes_at: @now, due_at: @now) : go_on(record)
        News.event(@db, "updated", record)
      end
    end

    # From the end of what is paid for, for so many months, or until somebody
    # resumes it (0).
    def pause(id, by:, months:)
      unless months.is_a?(Integer) && months.between?(0, MAX_PAUSE_MONTHS)
        raise InvalidRequest, "months must be between 0 and #{MAX_PAUSE_MONTHS}"
      end

      change(id) do |record|
        check_pause!(record, by)
        record.update(pauses: true, stopped_by: by,
                      resumes_at: months.zero? ? nil : Periods.months(record.row[:period_end], months))
        News.event(@db, "updated", record)
        News.email(@db, "pausing", record, "#{id}/#{@now.to_i}", by:, pauses_at: record.row[:period_end],
                                                                 resumes_at: record.row[:resumes_at])
      end
    end

    # What pays from now on. An overdue payment is tried again at once.
    def pay_with(id, method:, card_id:)
      Collect.check_method!(method, card_id)
      open_wallet(id) if method == "WALLET"
      change(id) do |record|
        raise Refused, "not_now" if %w[CANCELED JOINING].include?(record.status)

        SavedPaymentMethods.find!(@db, buyer_id: record.row[:buyer_id], id: card_id) if card_id
        record.update(method:, card_id:, **next_with_new_method(record))
        News.event(@db, "updated", record)
      end
    rescue SavedPaymentMethods::NotFound
      raise Refused, "card_unusable"
    end

    private

    # On the plan they have, instead of the one they were going to.
    def stay(record, by)
      return if record.next_plan.nil? || by != "BUYER"
      raise Refused, "not_now" if record.plan[:status] == "ENDED"

      record.update(next_plan_id: nil)
      News.event(@db, "updated", record)
    end

    def check_pause!(record, by)
      raise Refused, "payment_under_way" if record.in_flight?
      raise Refused, "not_now" unless %w[TRIALING ACTIVE].include?(record.status) && !record.row[:ends]
      raise Refused, "not_theirs" if record.row[:pauses] && record.row[:stopped_by] != by
    end

    def next_with_new_method(record)
      return { due_at: nil } if record.in_flight?
      return {} unless record.status == "PAST_DUE"

      record.update_charge(next_try_at: @now)
      { due_at: @now }
    end

    # Later payments happen inside a transaction, which is no place to open one.
    def open_wallet(id)
      row = Subscriptions.find!(@db, id)
      Wallet.open(@db, owner_id: row[:buyer_id], currency: @db[PLANS].where(id: row[:plan_id]).get(:currency))
    end

    def change(id)
      Jwallet::Shared::Db.transaction(@db) do
        record = Record.lock!(@db, id)
        yield record
        record.row
      end
    end

    def stop(record, by)
      # The shop has the last word on ending it.
      return if record.row[:ends] && [by, "SHOP"].include?(record.row[:stopped_by]) && !record.switching?

      timing = record.in_flight? ? { due_at: nil } : {}
      record.update(ends: true, pauses: false, resumes_at: nil, next_plan_id: nil, stopped_by: by, **timing)
      News.event(@db, "updated", record)
      News.email(@db, "ending", record, "#{record.row[:id]}/#{@now.to_i}", by:, ends_at: record.row[:period_end])
    end

    def go_on(record)
      timing = record.in_flight? ? { due_at: nil } : {}
      record.update(ends: false, pauses: false, resumes_at: nil, stopped_by: nil, **timing)
    end
  end
end
