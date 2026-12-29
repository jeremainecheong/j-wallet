# frozen_string_literal: true

require "date"

module Billing
  # Counts what merchants processed: orders paid, their volume and the fees
  # taken. The source is the ledger. Every payment posts once to its
  # merchant's pending account, and that index is ordered by time, so a range
  # costs only the payments in it. Finished days are stored by roll_up; a
  # read uses them where it can and counts the rest, so it is exact with or
  # without them. A split order has two payments and counts once.
  module Usage
    # A payment's time is its transaction's start, so a day is only final once
    # transactions begun before midnight have ended.
    SETTLE_SECONDS = 3600
    # Days counted for a merchant in one go, so that one with a long history does not take minutes.
    MOST_DAYS = 92
    EMPTY = { "payments" => 0, "volume" => 0, "fees" => 0 }.freeze

    module_function

    # Totals for [from, to), and the days in it that had payments:
    # {"payments", "volume", "fees", "days" => [{"day" => Date, ...}]}.
    def between(db, merchant_ids, from, to)
      days = Hash.new { |hash, day| hash[day] = EMPTY.dup }
      merchant_ids.each do |merchant_id|
        rows_for(db, merchant_id, from, to).each do |row|
          EMPTY.each_key { days[row[:day]][it] += Integer(row[it.to_sym]) }
        end
      end
      totals = EMPTY.to_h { |name, _| [name, days.values.sum { it[name] }] }
      totals.merge("days" => days.sort.map { |day, counts| { "day" => day }.merge(counts) })
    end

    # Brings merchants closer to today, those furthest behind first. Returns how many it moved: 0 when all are there.
    def roll_up(db, limit:, now: Time.now)
      today = (now - SETTLE_SECONDS).utc.to_date
      start_tracking(db, limit)
      due = db[USAGE_ROLLUPS].where { rolled_through < today }.order(:rolled_through).limit(limit).all
      due.each { |row| roll_merchant(db, row[:merchant_id], row[:rolled_through], [today, row[:rolled_through] + MOST_DAYS].min) }
      due.size
    end

    def rows_for(db, merchant_id, from, to)
      stored_from = midnight_at_or_after(from)
      rolled = db[USAGE_ROLLUPS].where(merchant_id:).get(:rolled_through)
      stored_to = [rolled, to.getutc.to_date].min if rolled
      return count(db, merchant_id, from, to) unless rolled && stored_from < stored_to

      db[USAGE_DAILY].where(merchant_id:, day: stored_from...stored_to).all +
        count(db, merchant_id, from, midnight(stored_from)) + count(db, merchant_id, midnight(stored_to), to)
    end

    def count(db, merchant_id, from, to)
      return [] unless from < to

      accounts = db[Ledger::ACCOUNTS].where(owner_type: "merchant", owner_id: merchant_id, purpose: "pending").select(:id)
      payments = Sequel[:payments]
      day = Sequel.lit("(postings.created_at AT TIME ZONE 'UTC')::DATE")
      db[Ledger::POSTINGS].join(Payments::TABLE, { journal_id: :journal_id })
                          .where(Sequel[:postings][:ledger_account_id] => accounts)
                          .where(Sequel[:postings][:created_at] => from...to)
                          .group(day)
                          .select(day.as(:day), Sequel.function(:count, payments[:order_id]).distinct.as(:payments),
                                  Sequel.cast(Sequel.function(:sum, payments[:amount]), :int8).as(:volume),
                                  Sequel.cast(Sequel.function(:sum, payments[:fee]), :int8).as(:fees)).all
    end

    # A merchant is tracked from the day it was created.
    def start_tracking(db, limit)
      merchants = Sequel[:merchants]
      fresh = db[Merchants::TABLE].left_join(USAGE_ROLLUPS, { merchant_id: :id })
                                  .where(Sequel[:usage_rollups][:merchant_id] => nil)
                                  .limit(limit)
                                  .select(merchants[:id], Sequel.lit("(merchants.created_at AT TIME ZONE 'UTC')::DATE"))
      db[USAGE_ROLLUPS].insert_conflict.insert(%i[merchant_id rolled_through], fresh)
    end

    def roll_merchant(db, merchant_id, from, to)
      Jwallet::Shared::Db.transaction(db) do
        rows = count(db, merchant_id, midnight(from), midnight(to))
        db[USAGE_DAILY].insert_conflict.multi_insert(rows.map { it.merge(merchant_id:) })
        db[USAGE_ROLLUPS].where(merchant_id:).update(rolled_through: to)
      end
    end

    def midnight(date) = Time.utc(date.year, date.month, date.day)

    def midnight_at_or_after(time)
      date = time.getutc.to_date
      midnight(date) == time ? date : date + 1
    end
    private_class_method :rows_for, :count, :start_tracking, :roll_merchant, :midnight, :midnight_at_or_after
  end
end
