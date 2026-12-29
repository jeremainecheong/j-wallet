# frozen_string_literal: true

module Reports
  # What a report email says about the shop's last day, week or month that is over.
  module Digest
    TOP = 3

    module_function

    # The data of the mailer's sales_report template, or nil when nothing happened.
    def call(db, merchant_id:, every:)
      from, to, before = days(every, Reports.calendar(db, merchant_id)[:today])
      found = Reports.sales(db, merchant_id:, from:, to:, compare_from: before.first, compare_to: before.last, item_limit: TOP)
      now, was = found.values_at(:totals, :totals_before)
      return if now[:orders].zero? && now[:kept].zero?

      { merchant: Merchants.find!(db, merchant_id)[:name], every:, from: from.iso8601, to: to.iso8601,
        currency: found[:currency], **amounts(now), before_minor: was[:sales], tax_minor: tax(found[:taxes]),
        items: found[:items].reject { it[:name].empty? }.map { { name: it[:name], quantity: it[:quantity] } },
        best_day: every == "DAY" ? nil : best_day(found) }
    end

    # [first day, last day, the days before to compare with]. A day is held
    # against the same weekday, because a Saturday is nothing like a Friday.
    def days(every, today)
      case every
      when "DAY" then [today - 1, today - 1, (today - 8)..(today - 8)]
      when "WEEK"
        monday = today - (today.cwday - 1)
        [monday - 7, monday - 1, (monday - 14)..(monday - 8)]
      else
        first = Date.new(today.year, today.month, 1)
        [first << 1, first - 1, (first << 2)..((first << 1) - 1)]
      end
    end

    def amounts(totals)
      { orders: totals[:orders], sales_minor: totals[:sales], refunds_minor: totals[:refunds], kept_minor: totals[:kept] }
    end

    def tax(rates) = rates.reject { it[:name].empty? }.sum { it[:tax] - it[:tax_refunded] }

    # By day even where the report adds a long stretch up by week.
    def best_day(found)
      best = found[:times].max_by { it[:sales] }
      best && best[:key].match?(/\A\d{4}-\d{2}-\d{2}\z/) ? best[:key] : nil
    end
    private_class_method :days, :amounts, :tax, :best_day
  end
end
