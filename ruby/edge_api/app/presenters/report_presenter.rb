# frozen_string_literal: true

# Reports as the dashboard reads them. Amounts are in minor units.
module ReportPresenter
  FIGURES = %w[orders sales refunds rewards fees disputes prepaid other kept payouts payout_fees].freeze
  PARTS = %w[tax tips shipping].freeze
  SERIES = %w[times methods channels locations].freeze
  TAX = %w[name percent_ppm sales tax refunds tax_refunded].freeze
  ENTRY = %w[id type channel merchant_reference gross fee reward prepaid net].freeze

  module_function

  def sales(report)
    {
      "object" => "sales_report", **pick(report, %w[from to today time_zone item_count]), "bucket" => report.bucket.downcase,
      "currency" => report.currency.downcase, "currencies" => report.currencies.map(&:downcase),
      "totals" => totals(report.totals, report.parts), "before" => before(report), **series(report),
      "week" => report.week.map { pick(it, %w[key orders sales]) }, "items" => report.items.map { item(it) },
      "taxes" => report.taxes.map { pick(it, TAX) }
    }
  end

  def entries(page)
    { "object" => "list", "data" => page.entries.map { entry(it) }, "next" => page.next.presence,
      "time_zone" => page.time_zone }
  end

  # A report, and what was held for the shop at both ends of its days.
  def statement(statement)
    accounts = statement.accounts.map { pick(it, %w[purpose opening closing]) }
    { **sales(statement.report), "object" => "statement", **pick(statement, %w[opening closing]), "accounts" => accounts }
  end

  def journal(journal)
    entries = journal.entries.map do |entry|
      { "day" => entry.day, "lines" => entry.lines.map { { **pick(it, %w[name amount]), "account" => it.account.downcase } } }
    end
    { "object" => "list", "currency" => journal.currency.downcase, "data" => entries }
  end

  def books(books)
    { "object" => "books", "program" => books.program.downcase, **pick(books, %w[untaxed saved]),
      "accounts" => books.accounts.to_h.transform_keys(&:downcase) }
  end

  def emails(emails) = { "object" => "report_emails", "every" => emails.every.map(&:downcase), "address" => emails.address }

  def before(report)
    return if report.compare_from.empty?

    { "from" => report.compare_from, "to" => report.compare_to, "totals" => totals(report.totals_before, report.parts_before),
      "times" => report["times_before"].map { keyed(it) } }
  end

  def calendar(calendar) = pick(calendar, %w[time_zone today])
  def series(report) = SERIES.to_h { |name| [name, report[name].map { keyed(it) }] }
  def totals(figures, parts) = pick(figures, FIGURES).merge(pick(parts, PARTS))
  def item(item) = { **pick(item, %w[name detail quantity amount tax]), "product" => item.product_id.presence }

  def entry(entry)
    ids = { "location" => entry.location_id.presence, "order" => entry.order_id.presence }
    { **pick(entry, ENTRY), **ids, "at" => Time.at(entry.at.seconds).utc.iso8601, "currency" => entry.currency.downcase,
                                   "paid_with" => entry.paid_with.downcase.presence }
  end

  def keyed(figures) = pick(figures, ["key", *FIGURES])
  def pick(message, names) = names.to_h { [it, message[it]] }
end
