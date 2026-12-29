# frozen_string_literal: true

require "jwallet/core/reports_service"

RSpec.describe Jwallet::Core::ReportsService, :db do
  def v1 = Jwallet::Core::V1

  subject(:reports) { described_class.new(db:) }

  let(:merchant_id) { new_merchant(fee_bps: 300) }
  let(:today) { Time.now.utc.to_date }

  def sell(amount)
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: new_order(merchant_id, amount),
                                 wallet_id: new_wallet(balance: amount))
  end

  def report(**)
    reports.get_sales_report(v1::GetSalesReportRequest.new(merchant_id:, from: today.iso8601, to: today.iso8601, **), nil)
  end

  it "reports sales next to other days, and every change behind them" do
    sell(20_00)
    found = report(compare_from: (today - 7).iso8601, compare_to: (today - 7).iso8601)
    expect(found).to have_attributes(bucket: "HOUR", currency: "USD", time_zone: "UTC", compare_to: (today - 7).iso8601)
    expect(found.totals).to have_attributes(orders: 1, sales: 20_00, fees: 60, kept: 19_40)
    expect(found.totals_before).to have_attributes(sales: 0)
    expect([found.times.size, found.times_before.size, found.items.size]).to eq([24, 24, 1])
    expect(report.totals_before).to be_nil

    entries = reports.list_report_entries(v1::ListReportEntriesRequest.new(merchant_id:, from: today.iso8601, to: today.iso8601),
                                          nil)
    expect(entries.next).to eq("")
    expect(entries.entries.first).to have_attributes(type: "payment", paid_with: "WALLET", gross: 20_00, net: 19_40,
                                                     location_id: "")
  end

  it "sets the shop's clock" do
    request = v1::SetReportTimeZoneRequest.new(merchant_id:, time_zone: "Asia/Singapore")
    expect(reports.set_report_time_zone(request, nil).time_zone).to eq("Asia/Singapore")
    expect(report.time_zone).to eq("Asia/Singapore")
    calendar = reports.get_report_calendar(v1::GetReportCalendarRequest.new(merchant_id:), nil)
    expect(calendar).to have_attributes(time_zone: "Asia/Singapore", today: (Time.now.utc + (8 * 3600)).to_date.iso8601)
    request.time_zone = "Nowhere"
    expect { reports.set_report_time_zone(request, nil) }.to raise_error(GRPC::InvalidArgument)
  end

  it "works out finished days ahead of anybody asking" do
    allow(Reports).to receive(:sweep).and_return(3)
    expect(reports.build_reports(v1::BuildReportsRequest.new, nil).shops).to eq(3)
  end

  it "gives a statement, the entries for the books, and how the books are kept" do
    sell(20_00)
    days = { merchant_id:, from: today.iso8601, to: today.iso8601 }
    statement = reports.get_statement(v1::GetStatementRequest.new(**days), nil)
    expect(statement).to have_attributes(opening: 0, closing: 19_40)
    expect(statement.accounts.map(&:purpose)).to eq(["pending"])
    expect(statement.report.totals.kept).to eq(19_40)

    entry = reports.get_journal(v1::GetJournalRequest.new(**days), nil).entries.first
    expect(entry.day).to eq(today.iso8601)
    expect(entry.lines.to_h { [it.account, it.amount] }).to eq("BALANCE" => 19_40, "SALES" => -20_00, "FEES" => 60)

    expect(reports.get_books(v1::GetBooksRequest.new(merchant_id:), nil)).to have_attributes(program: "XERO", saved: false)
    books = v1::Books.new(merchant_id:, program: "QUICKBOOKS", accounts: { "SALES" => "Coffee" })
    expect(reports.save_books(books, nil).accounts["SALES"]).to eq("Coffee")
  end

  it "refuses days it cannot read" do
    expect { report(from: "yesterday") }.to raise_error(GRPC::InvalidArgument)
    expect { report(location_id: "x") }.to raise_error(GRPC::InvalidArgument)
  end
end
