# frozen_string_literal: true

module App
  # /app/organisations/:organisation_id/reports: what a shop's sales came to.
  # merchant_id picks which of the organisation's merchants, as on the billing
  # page. Days are YYYY-MM-DD on the shop's own calendar.
  #
  #   GET sales      from, to; compare_from and compare_to; location, channel, currency, items
  #   GET entries    from, to; after, a page's next: every change, oldest first
  #   GET statement  from, to; currency: a report with what jwallet held before and after
  #   GET journal    from, to; currency; by, day or month: entries for a bookkeeping program
  #   GET books      program: how that program names the shop's accounts
  #   PUT books      {program, accounts: {account: code or name}, untaxed}
  #   GET calendar   what day it is at the shop
  #   GET emails     what the person asking gets by email
  #   PUT emails     {every: [day, week, month]}: all that they want
  #   PUT time_zone  {time_zone}: the clock the days go by
  class ReportsController < BaseController
    # Emails are each person's own choice, so reading the reports is enough.
    before_action do
      reading = request.get? || action_name == "save_emails"
      @organisation = require_permission!(reading ? "business.view" : "account.manage")
    end

    def sales
      request = V1::GetSalesReportRequest.new(merchant_id:, from: string_param(:from), to: string_param(:to),
                                              compare_from: string_param(:compare_from), compare_to: string_param(:compare_to),
                                              location_id: string_param(:location), channel: string_param(:channel).upcase,
                                              currency: string_param(:currency).upcase,
                                              item_limit: string_param(:items).to_i.clamp(0, 10_000))
      render json: ReportPresenter.sales(reports.get_sales_report(request, deadline: patient))
    end

    def entries
      request = V1::ListReportEntriesRequest.new(merchant_id:, from: string_param(:from), to: string_param(:to),
                                                 after: string_param(:after))
      render json: ReportPresenter.entries(reports.list_report_entries(request, deadline: patient))
    end

    def time_zone
      request = V1::SetReportTimeZoneRequest.new(merchant_id:, time_zone: string_param(:time_zone))
      set = reports.set_report_time_zone(request, deadline:)
      record("time_zone.changed", target: set.time_zone)
      render json: ReportPresenter.calendar(set)
    end

    def calendar
      request = V1::GetReportCalendarRequest.new(merchant_id:)
      render json: ReportPresenter.calendar(reports.get_report_calendar(request, deadline:))
    end

    def statement
      request = V1::GetStatementRequest.new(**span)
      render json: ReportPresenter.statement(reports.get_statement(request, deadline: patient))
    end

    def journal
      request = V1::GetJournalRequest.new(**span, by: string_param(:by).upcase)
      render json: ReportPresenter.journal(reports.get_journal(request, deadline: patient))
    end

    def books
      request = V1::GetBooksRequest.new(merchant_id:, program: string_param(:program).upcase)
      render json: ReportPresenter.books(reports.get_books(request, deadline:))
    end

    def save_books
      accounts = params[:accounts].respond_to?(:to_unsafe_h) ? params[:accounts].to_unsafe_h : {}
      books = V1::Books.new(merchant_id:, program: string_param(:program).upcase, untaxed: string_param(:untaxed),
                            accounts: accounts.to_h { |account, name| [account.upcase, name.to_s] })
      saved = reports.save_books(books, deadline:)
      record("books.changed", target: saved.program)
      render json: ReportPresenter.books(saved)
    end

    def emails
      render json: ReportPresenter.emails(reports.get_report_emails(V1::GetReportEmailsRequest.new(merchant_id:, user_id:),
                                                                    deadline:))
    end

    def save_emails
      every = Array(params[:every]).first(3).map { it.to_s.upcase }
      request = V1::SetReportEmailsRequest.new(merchant_id:, user_id:, every:)
      render json: ReportPresenter.emails(reports.set_report_emails(request, deadline:))
    end

    private

    def span
      { merchant_id:, from: string_param(:from), to: string_param(:to), currency: string_param(:currency).upcase }
    end

    # The first report of a shop with a long history adds up all of it.
    def patient = Time.now + 20
    def reports = CoreClient.reports
    def merchant_id = merchant_of(@organisation)
  end
end
