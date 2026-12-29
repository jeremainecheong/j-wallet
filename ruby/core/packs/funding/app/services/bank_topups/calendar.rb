# frozen_string_literal: true

require "date"

module BankTopups
  # When money from a US bank arrives: four business days after Stripe takes
  # the payment, which it does until 9 pm Eastern. Banks rest on weekends and
  # on the Federal Reserve's holidays.
  module Calendar
    BUSINESS_DAYS = 4
    CUTOFF_HOUR = 21
    # [month, weekday, nth]; nth -1 is the last one.
    FLOATING = [[1, 1, 3], [2, 1, 3], [5, 1, -1], [9, 1, 1], [10, 1, 2], [11, 4, 4]].freeze
    FIXED = [[1, 1], [6, 19], [7, 4], [11, 11], [12, 25]].freeze

    module_function

    # The date the money of a debit accepted at this time should be there.
    def arrival(time)
      day = eastern(time)
      day = next_open(day) unless open?(day.to_date) && day.hour < CUTOFF_HOUR
      BUSINESS_DAYS.times.reduce(day.to_date) { |date, _| next_open(date) }
    end

    def next_open(day)
      day = day.to_date + 1
      day += 1 until open?(day)
      day
    end

    def open?(date) = !date.saturday? && !date.sunday? && !holidays(date.year).include?(date)

    # A fixed holiday on a Sunday is kept on Monday; on a Saturday, not at all.
    def holidays(year)
      fixed = FIXED.map { |month, day| Date.new(year, month, day) }.map { |date| date.sunday? ? date + 1 : date }
      fixed + FLOATING.map { |month, weekday, nth| nth_weekday(year, month, weekday, nth) }
    end

    def nth_weekday(year, month, weekday, nth)
      days = (Date.new(year, month, 1)..Date.new(year, month, -1)).select { |date| date.wday == weekday }
      nth.negative? ? days.last : days[nth - 1]
    end

    # US clocks go forward on March's second Sunday and back on November's
    # first, at 2 am.
    def eastern(time)
      utc = time.to_time.utc
      forward, back = [[3, 2, 7], [11, 1, 6]].map do |month, nth, hour|
        Time.utc(utc.year, month, nth_weekday(utc.year, month, 0, nth).day, hour)
      end
      utc.getlocal(utc >= forward && utc < back ? "-04:00" : "-05:00")
    end
    private_class_method :next_open, :open?, :holidays, :nth_weekday, :eastern
  end
end
