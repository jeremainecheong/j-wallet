# frozen_string_literal: true

require "date"

module Schedules
  # Which dates a schedule falls on, and what moment each is.
  module Calendar
    HOUR = 9
    DAYS = { "WEEK" => 7, "FORTNIGHT" => 14 }.freeze

    module_function

    # Checked {every:, first_on:, until_on:} from what a person entered.
    def terms(every:, first_on:, until_on:)
      raise InvalidRequest, "Choose how often" unless EVERY.include?(every)

      first_on = date(first_on) or raise InvalidRequest, "Choose a first date"
      # Yesterday is still today somewhere.
      unless first_on.between?(Date.today - 1, Date.today.next_year(MAX_YEARS))
        raise InvalidRequest, "Pick a first date from today up to #{MAX_YEARS} years ahead"
      end

      until_on = every == "ONCE" ? nil : date(until_on)
      raise InvalidRequest, "The last date must be after the first" if until_on && until_on < first_on

      { every:, first_on:, until_on: }
    end

    # The first date after this day, or nil when the schedule is over by then.
    # Counted from the first date, so months do not drift: 31 Jan, 28 Feb, 31 Mar.
    def after(schedule, day)
      first, every, last = schedule.values_at(:first_on, :every, :until_on)
      date = first > day ? first : following(first, every, day)
      date unless date.nil? || (last && date > last)
    end

    def following(first, every, day)
      return if every == "ONCE"
      return first + ((((day - first).to_i / DAYS[every]) + 1) * DAYS[every]) if DAYS.key?(every)

      months = ((day.year - first.year) * 12) + day.month - first.month
      [months, months + 1].map { first >> it }.find { it > day }
    end

    # Nine in the morning of that date in the owner's time zone.
    def morning(db, date, time_zone)
      return if date.nil?

      raise InvalidRequest, "Unknown time zone" unless time_zone.to_s.match?(%r{\A[A-Za-z0-9_+\-/]{1,64}\z})

      db.get(Sequel.lit("(?::DATE::TIMESTAMP + ?::INTERVAL) AT TIME ZONE ?", date.iso8601, "#{HOUR} hours", time_zone))
    rescue Sequel::DatabaseError => e
      raise unless e.message.include?("time zone")

      raise InvalidRequest, "Unknown time zone"
    end

    def today(db, time_zone) = db.get(Sequel.lit("(now() AT TIME ZONE ?)::DATE", time_zone))

    def date(value)
      return value if value.is_a?(Date)

      Date.iso8601(value) unless value.to_s.empty?
    rescue Date::Error
      raise InvalidRequest, "Dates must look like 2027-06-30"
    end
    private_class_method :following, :date
  end
end
