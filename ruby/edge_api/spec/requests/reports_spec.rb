# frozen_string_literal: true

RSpec.describe "Reports", type: :request do
  let(:reports) { instance_double(PB::ReportsService::Stub) }
  let(:base) { "/app/organisations/#{organisation_id}/reports" }
  let(:figures) { { orders: 3, sales: 30_00, refunds: 5_00, fees: 90, kept: 24_10 } }
  let(:report) do
    PB::SalesReport.new(
      from: "2026-12-01", to: "2026-12-02", today: "2026-12-29", time_zone: "America/New_York", currency: "USD", bucket: "DAY",
      currencies: ["USD"], totals: PB::ReportFigures.new(**figures), parts: PB::ReportParts.new(tax: 2_04, tips: 1_00),
      times: [PB::ReportFigures.new(key: "2026-12-01", **figures), PB::ReportFigures.new(key: "2026-12-02")],
      items: [PB::ReportItem.new(name: "Bun", quantity: 2, amount: 9_00, tax: 73)], item_count: 1,
      taxes: [PB::ReportTax.new(name: "Sales tax", percent_ppm: 88_750, sales: 30_00, tax: 2_45, refunds: 5_00, tax_refunded: 41)]
    )
  end

  before do
    CoreClient.stub!(reports:)
    allow(reports).to receive_messages(get_sales_report: report)
    sign_in_as(:owner)
    member_of_organisation(:owner, permissions: %w[business.view account.manage])
  end

  it "shows sales over some days" do
    get "#{base}/sales", params: { from: "2026-12-01", to: "2026-12-02", channel: "till", location: "l-1" },
                         headers: session_headers
    expect(response).to have_http_status(:ok)
    expect(json).to include("currency" => "usd", "bucket" => "day", "before" => nil, "item_count" => 1)
    expect(json["totals"]).to include("sales" => 30_00, "kept" => 24_10, "tax" => 2_04, "tips" => 1_00, "shipping" => 0)
    expect(json["times"].map { it["key"] }).to eq(%w[2026-12-01 2026-12-02])
    expect(json["items"]).to eq([{ "name" => "Bun", "detail" => "", "quantity" => 2, "amount" => 9_00, "tax" => 73,
                                   "product" => nil }])
    asked = have_attributes(merchant_id:, from: "2026-12-01", to: "2026-12-02", compare_from: "", channel: "TILL",
                            location_id: "l-1")
    expect(reports).to have_received(:get_sales_report).with(asked, any_args)
  end

  it "shows the days it is compared with" do
    report.compare_from = "2026-11-29"
    report.compare_to = "2026-11-30"
    report.totals_before = PB::ReportFigures.new(sales: 20_00)
    report.parts_before = PB::ReportParts.new
    get "#{base}/sales", params: { from: "2026-12-01", to: "2026-12-02" }, headers: session_headers
    expect(json["before"]).to include("from" => "2026-11-29", "to" => "2026-11-30", "totals" => include("sales" => 20_00))
  end

  it "lists every change behind the figures" do
    entry = PB::ReportEntry.new(id: "j-1", at: Google::Protobuf::Timestamp.new(seconds: 1_796_000_000), type: "payment",
                                paid_with: "CARD", channel: "TILL", currency: "USD", order_id: "o-1",
                                gross: 10_00, fee: -59, net: 9_41)
    allow(reports).to receive(:list_report_entries)
      .and_return(PB::ListReportEntriesResponse.new(entries: [entry], next: "2026-12-01T00:00:00.000001Z", time_zone: "UTC"))
    get "#{base}/entries", params: { from: "2026-12-01", to: "2026-12-02" }, headers: session_headers
    expect(json).to include("next" => "2026-12-01T00:00:00.000001Z", "time_zone" => "UTC")
    expect(json["data"].first).to include("type" => "payment", "paid_with" => "card", "order" => "o-1", "location" => nil,
                                          "net" => 9_41)
  end

  it "sets the shop's clock, and notes who did" do
    calendar = PB::ReportCalendar.new(time_zone: "Europe/Paris", today: "2026-12-29")
    allow(reports).to receive_messages(set_report_time_zone: calendar, get_report_calendar: calendar)
    put "#{base}/time_zone", params: { time_zone: "Europe/Paris" }, headers: session_headers
    expect(json).to eq("time_zone" => "Europe/Paris", "today" => "2026-12-29")
    get "#{base}/calendar", headers: session_headers
    expect(json).to eq("time_zone" => "Europe/Paris", "today" => "2026-12-29")
    expect(accounts_stub).to have_received(:record_audit_event)
      .with(have_attributes(action: "time_zone.changed", target: "Europe/Paris"), any_args)
  end

  it "states what was held before and after the days, and gives entries for the books" do
    accounts = [PB::StatementAccount.new(purpose: "pending", opening: 5_00, closing: 29_10)]
    statement = PB::Statement.new(report:, opening: 5_00, closing: 29_10, accounts:)
    lines = [PB::JournalLine.new(account: "BALANCE", amount: 2_00),
             PB::JournalLine.new(account: "TAX", name: "Sales tax", amount: -2_00)]
    journal = PB::Journal.new(currency: "USD", entries: [PB::JournalEntry.new(day: "2026-12-01", lines:)])
    allow(reports).to receive_messages(get_statement: statement, get_journal: journal)
    days = { from: "2026-12-01", to: "2026-12-02" }
    get "#{base}/statement", params: days, headers: session_headers
    expect(json).to include("object" => "statement", "opening" => 5_00, "closing" => 29_10, "totals" => include("kept" => 24_10),
                            "accounts" => [{ "purpose" => "pending", "opening" => 5_00, "closing" => 29_10 }])
    get "#{base}/journal", params: { **days, by: "month" }, headers: session_headers
    expect(json["data"].first["lines"]).to include("account" => "tax", "name" => "Sales tax", "amount" => -2_00)
    expect(reports).to have_received(:get_journal).with(have_attributes(by: "MONTH", from: "2026-12-01"), any_args)
  end

  it "keeps the names of the shop's accounts, and notes who changed them" do
    allow(reports).to receive(:save_books) { |books, **| books }
    put "#{base}/books", params: { program: "xero", accounts: { sales: "200" }, untaxed: "No VAT" }, headers: session_headers
    expect(json).to include("program" => "xero", "accounts" => { "sales" => "200" }, "untaxed" => "No VAT")
    expect(accounts_stub).to have_received(:record_audit_event).with(have_attributes(action: "books.changed"), any_args)
    member_of_organisation(:viewer, permissions: %w[business.view])
    put "#{base}/books", params: { program: "xero" }, headers: session_headers
    expect(response).to have_http_status(:forbidden)
  end

  it "lets anyone who reads the reports choose which they get by email" do
    member_of_organisation(:viewer, permissions: %w[business.view])
    allow(reports).to receive(:set_report_emails) { |request, **| PB::ReportEmails.new(every: request.every.to_a, address: "ada@example.com") }
    put "#{base}/emails", params: { every: %w[day month] }, headers: session_headers
    expect(json).to include("every" => %w[day month], "address" => "ada@example.com")
    expect(reports).to have_received(:set_report_emails).with(have_attributes(every: %w[DAY MONTH], user_id: be_present),
                                                              any_args)
  end

  it "keeps the shop's figures from a cashier" do
    member_of_organisation(:cashier, permissions: %w[till.sell])
    %w[sales entries calendar statement journal books emails].each do |page|
      get "#{base}/#{page}", params: { from: "2026-12-01", to: "2026-12-02" }, headers: session_headers
      expect(response).to have_http_status(:forbidden)
    end
    put "#{base}/time_zone", params: { time_zone: "UTC" }, headers: session_headers
    expect(response).to have_http_status(:forbidden)
    expect(reports).not_to have_received(:get_sales_report)
  end
end
