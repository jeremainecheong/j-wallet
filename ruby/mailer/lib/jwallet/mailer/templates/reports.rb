# frozen_string_literal: true

require "date"

module Jwallet
  module Mailer
    # A shop's figures, to the people on its team who asked for them.
    module Templates
      # What the period is called, in a subject and as a title.
      REPORT_PERIODS = {
        "DAY" => ->(from, _) { ["yesterday", from.strftime("%A, %-d %B"), "the #{from.strftime('%A')} before"] },
        "WEEK" => ->(from, to) { ["last week", "#{from.strftime('%-d %B')} to #{to.strftime('%-d %B')}", "the week before"] },
        "MONTH" => ->(from, _) { ["in #{from.strftime('%B')}", from.strftime("%B %Y"), "the month before"] }
      }.freeze

      REPORT_CHANGE = lambda do |now, was, than|
        next "Nothing was sold #{than}." unless was.positive?

        percent = ((now - was) * 100.0 / was).round
        next "About the same as #{than}." if percent.zero?

        next "#{(now / was.to_f).round} times #{than}." if percent >= 900

        percent.positive? ? "#{percent}% more than #{than}." : "#{-percent}% less than #{than}."
      end

      REPORT_ROWS = lambda do |d|
        rows = [["Orders", d["orders"].to_s]]
        rows << ["Average order", Format.money(d["sales_minor"] / d["orders"], d["currency"])] if d["orders"].positive?
        rows << ["Refunds", Format.money(-d["refunds_minor"], d["currency"])] if d["refunds_minor"].positive?
        rows << ["You keep, after fees", money(d, "kept_minor")]
        rows << ["Best day", Date.iso8601(d["best_day"]).strftime("%A, %-d %B")] if d["best_day"]
        rows << ["Sales tax to put aside", money(d, "tax_minor")] if d["every"] == "MONTH" && d["tax_minor"].to_i.positive?
        sold = d["items"].to_a.map { |item| "#{item['quantity']} × #{item['name']}" }
        rows << ["Sold the most", sold.join(", ")] if sold.any?
        rows
      end

      define("sales_report", "reports", needs: %w[merchant every from to currency orders sales_minor refunds_minor kept_minor
                                                  before_minor]) do |d, links|
        from, to = d.values_at("from", "to").map { Date.iso8601(it) }
        at, title, than = REPORT_PERIODS.fetch(d["every"]).call(from, to)
        change = REPORT_CHANGE.call(d["sales_minor"], d["before_minor"], than)
        sales = money(d, "sales_minor")
        button = ["See the report", links.report(d["from"], d["to"])]
        button = ["See your statement", links.statement(d["from"][0, 7])] if d["every"] == "MONTH"
        Content.new(
          subject: "#{sales} #{at} at #{d['merchant']}", preview: change,
          eyebrow: "Sales at #{d['merchant']}", title:, amount: sales,
          blocks: [[:text, change], [:rows, REPORT_ROWS.call(d)], [:button, *button],
                   [:link, "Change or stop these emails", links.report_emails]],
          reason: "You are getting this because you asked for your shop's sales by email."
        )
      end
    end
  end
end
