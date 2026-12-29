# frozen_string_literal: true

module App
  # /app/organisations/:organisation_id/reports: what a shop's sales came to.
  # merchant_id picks which of the organisation's merchants, as on the billing
  # page. Days are YYYY-MM-DD on the shop's own calendar.
  #
  #   GET sales      from, to; compare_from and compare_to; location, channel, currency, items
  #   GET entries    from, to; after, a page's next: every change, oldest first
  #   GET calendar   what day it is at the shop
  #   PUT time_zone  {time_zone}: the clock the days go by
  class ReportsController < BaseController
    before_action { @organisation = require_permission!(request.get? ? "business.view" : "account.manage") }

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

    private

    # The first report of a shop with a long history adds up all of it.
    def patient = Time.now + 20
    def reports = CoreClient.reports
    def merchant_id = merchant_of(@organisation)
  end
end
