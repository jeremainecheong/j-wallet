# frozen_string_literal: true

require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for the reports pack.
    class ReportsService < Jwallet::Core::V1::ReportsService::Service
      include GrpcSupport

      FIGURES = %i[totals totals_before].freeze
      SERIES = %i[times times_before methods channels locations week].freeze
      PARTS = %i[parts parts_before].freeze

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def get_sales_report(request, _call)
        handle do
          filters = given(request, %i[location_id channel currency])
          compare = given(request, %i[compare_from compare_to]).transform_values { day(it) }
          report(::Reports.sales(@db, merchant_id: request.merchant_id, from: day(request.from), to: day(request.to),
                                      **compare, **filters, item_limit: item_limit(request)))
        end
      end

      def get_statement(request, _call)
        handle do
          found = ::Reports.statement(@db, **span(request))
          V1::Statement.new(report: report(found), **found.slice(:opening, :closing),
                            accounts: found[:accounts].map { V1::StatementAccount.new(**it) })
        end
      end

      def get_journal(request, _call)
        handle do
          found = ::Reports.journal(@db, **span(request), by: request.by.empty? ? "DAY" : request.by)
          entries = found[:entries].map do |entry|
            V1::JournalEntry.new(day: entry[:day].iso8601, lines: entry[:lines].map { V1::JournalLine.new(**it) })
          end
          V1::Journal.new(currency: found[:currency], entries:)
        end
      end

      def get_books(request, _call)
        handle do
          books(request.merchant_id, ::Reports::Books.find(@db, request.merchant_id, **given(request, %i[program])))
        end
      end

      def save_books(request, _call)
        handle do
          books(request.merchant_id, ::Reports::Books.save(@db, merchant_id: request.merchant_id, program: request.program,
                                                                accounts: request.accounts.to_h, untaxed: request.untaxed))
        end
      end

      def list_report_entries(request, _call)
        handle do
          page = ::Reports.entries(@db, merchant_id: request.merchant_id, from: day(request.from), to: day(request.to),
                                        after: request.after.empty? ? nil : request.after)
          V1::ListReportEntriesResponse.new(entries: page[:entries].map { entry(it) }, next: page[:next].to_s,
                                            time_zone: page[:time_zone])
        end
      end

      def get_report_calendar(request, _call) = handle { calendar(request.merchant_id) }

      def set_report_time_zone(request, _call)
        handle do
          Merchants.set_time_zone!(@db, merchant_id: request.merchant_id, time_zone: request.time_zone)
          ::Reports::Emails.replan!(@db, request.merchant_id)
          calendar(request.merchant_id)
        end
      end

      def get_report_emails(request, _call)
        handle { V1::ReportEmails.new(**::Reports::Emails.find(@db, merchant_id: request.merchant_id, user_id: request.user_id)) }
      end

      def set_report_emails(request, _call)
        handle do
          V1::ReportEmails.new(**::Reports::Emails.choose(@db, merchant_id: request.merchant_id, user_id: request.user_id,
                                                               every: request.every.to_a))
        end
      end

      def send_report_emails(_request, _call)
        handle { V1::SendReportEmailsResponse.new(due: ::Reports::Emails.run(@db)) }
      end

      def build_reports(_request, _call)
        handle { V1::BuildReportsResponse.new(shops: ::Reports.sweep(@db)) }
      end

      private

      def span(request)
        { merchant_id: request.merchant_id, from: day(request.from), to: day(request.to), **given(request, %i[currency]) }
      end

      def books(merchant_id, found) = V1::Books.new(merchant_id:, **found)

      def given(request, names) = names.to_h { [it, request[it.to_s]] }.reject { |_, value| value.empty? }

      def item_limit(request) = request.item_limit.zero? ? ::Reports::ITEM_LIMIT : request.item_limit

      def calendar(merchant_id)
        found = ::Reports.calendar(@db, merchant_id)
        V1::ReportCalendar.new(time_zone: found[:time_zone], today: found[:today].iso8601)
      end

      def day(text)
        Date.strptime(text, "%Y-%m-%d")
      rescue Date::Error
        raise ArgumentError, "#{text.inspect} is not a day, YYYY-MM-DD"
      end

      def report(found)
        V1::SalesReport.new(
          **%i[from to compare_from compare_to today].to_h { [it, found[it].to_s] },
          **found.slice(:time_zone, :currency, :currencies, :bucket, :item_count),
          **FIGURES.to_h { [it, found[it] && V1::ReportFigures.new(**found[it])] },
          **PARTS.to_h { [it, found[it] && V1::ReportParts.new(**found[it])] },
          **SERIES.to_h { |name| [name, found.fetch(name, []).map { V1::ReportFigures.new(**it) }] },
          items: found[:items].map { V1::ReportItem.new(**it, product_id: it[:product_id].to_s) },
          taxes: found[:taxes].map { V1::ReportTax.new(**it) }
        )
      end

      def entry(row)
        V1::ReportEntry.new(
          id: row[:journal_id], at: Google::Protobuf::Timestamp.new(seconds: row[:at].to_i, nanos: row[:at].nsec),
          location_id: row[:location_id] == ::Reports::NOWHERE ? "" : row[:location_id],
          paid_with: row[:method], order_id: row[:order_id].to_s, merchant_reference: row[:merchant_reference].to_s,
          **row.slice(:type, :channel, :currency, :gross, :fee, :reward, :prepaid, :net)
        )
      end
    end
  end
end
