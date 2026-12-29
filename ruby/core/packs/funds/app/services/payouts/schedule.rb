# frozen_string_literal: true

require "date"

module Payouts
  # When a shop's regular payouts run: every day unless it chose otherwise.
  # The day is the UTC day of the daily-payouts run (orchestrator).
  Schedule = Data.define(:frequency, :weekday, :day_of_month) do
    def self.of(db, merchant_id)
      row = db[SCHEDULES].where(merchant_id:).first
      row ? new(**row.slice(:frequency, :weekday, :day_of_month)) : daily
    end

    def self.daily = new(frequency: "DAILY", weekday: nil, day_of_month: nil)

    def self.set(db, merchant_id:, frequency:, weekday: nil, day_of_month: nil, updated_by: nil)
      schedule = new(frequency:, weekday: (weekday if frequency == "WEEKLY"),
                     day_of_month: (day_of_month if frequency == "MONTHLY"))
      schedule.validate!
      Merchants.find!(db, merchant_id)
      changes = { **schedule.to_columns, updated_by:, updated_at: Sequel::CURRENT_TIMESTAMP }
      Jwallet::Shared::Db.transaction(db) do
        db[SCHEDULES].insert_conflict(target: :merchant_id, update: changes).insert(merchant_id:, **changes)
      end
      schedule
    end

    # Narrows a dataset with a merchant id column to the merchants whose
    # schedule names this date.
    def self.due_on(dataset, merchant_column, date)
      today = Sequel.|({ frequency: nil }, { frequency: "DAILY" }, { frequency: "WEEKLY", weekday: date.cwday },
                       { frequency: "MONTHLY", day_of_month: month_days(date) })
      dataset.left_join(SCHEDULES.as(:schedule), { merchant_id: merchant_column }).where(today)
    end

    def self.month_days(date) = date == Date.new(date.year, date.month, -1) ? [date.day, 31] : [date.day]

    def validate!
      raise InvalidRequest, "frequency must be daily, weekly, monthly or manual" unless FREQUENCIES.include?(frequency)
      raise InvalidRequest, "weekday must be 1 (Monday) to 7 (Sunday)" if frequency == "WEEKLY" && !(1..7).cover?(weekday)
      return unless frequency == "MONTHLY" && !((1..28).cover?(day_of_month) || day_of_month == 31)

      raise InvalidRequest, "day_of_month must be 1 to 28, or 31 for the last day"
    end

    def on?(date)
      case frequency
      when "DAILY" then true
      when "WEEKLY" then date.cwday == weekday
      when "MONTHLY" then self.class.month_days(date).include?(day_of_month)
      else false
      end
    end

    # The next run after now, or nil when payouts only happen on request.
    def next_run(now = Time.now.utc)
      first = now.hour >= RUN_HOUR_UTC ? now.to_date + 1 : now.to_date
      day = (first..(first + 31)).find { on?(it) } or return nil
      Time.utc(day.year, day.month, day.day, RUN_HOUR_UTC)
    end

    def to_columns = { frequency:, weekday:, day_of_month: }

    def to_h
      { "frequency" => frequency, "weekday" => weekday, "day_of_month" => day_of_month, "next_run" => next_run&.iso8601 }
    end
  end
end
