# frozen_string_literal: true

RSpec.describe "Invoices API", type: :request do
  let(:invoices) { instance_double(PB::InvoicesService::Stub) }
  let(:id) { "5b8a3c1e-4d2f-4e6a-9b7c-1f0e2d3c4b5a" }

  def at(seconds) = Google::Protobuf::Timestamp.new(seconds:)

  def invoice(status: :INVOICE_STATUS_SENT, kind: :INVOICE_KIND_INVOICE, **)
    PB::Invoice.new(id:, merchant_id:, kind:, status:, number: "INV-0042", code: "k7m2p9xq4rt8w3hn5cbz",
                    customer_name: "Ada Lowe",
                    customer_email: "ada@lowe.example", currency: "USD", subtotal_minor: 40_000, tax_minor: 3_300,
                    lines: [PB::InvoiceLine.new(name: "Plan", quantity: "2.5", price_minor: 16_000, amount_minor: 43_300,
                                                tax_minor: 3_300)],
                    taxes: [PB::TaxAmount.new(name: "Sales tax", percent_ppm: 82_500, amount_minor: 3_300)], total_minor: 43_300,
                    remaining_minor: 43_300, due_now_minor: 43_300, issued_on: "2026-12-29", due_on: "2027-01-31", remind: true,
                    created_at: at(1_796_000_000), sent_at: at(1_796_000_100), **)
  end

  def answer(**) = PB::InvoiceResponse.new(invoice: invoice(**))

  before do
    CoreClient.stub!(invoices:)
    allow(invoices).to receive(:get_invoice_settings)
      .and_return(PB::InvoiceSettings.new(address: "1 Lane", note: "Thanks", due_days: 21, remind: true, today: "2027-01-05"))
  end

  it "starts a draft with what the shop set up for new ones" do
    allow(invoices).to receive(:create_invoice).and_return(answer(status: :INVOICE_STATUS_DRAFT, number: "", sent_at: nil,
                                                                  issued_on: ""))
    post "/v1/invoices", params: { customer_name: "Ada Lowe", part_payments: true,
                                   lines: [{ name: "Plan", quantity: "2.5", price: 16_000 },
                                           { name: "Pots", price: 0, tax_rate: "none" }] },
                         headers: auth_headers("Idempotency-Key" => "plan"), as: :json
    expect(json).to include("object" => "invoice", "status" => "draft", "url" => nil, "number" => nil, "deposit" => nil,
                            "taxes" => [{ "name" => "Sales tax", "percent_ppm" => 82_500, "amount" => 3_300 }])
    expect(invoices).to have_received(:create_invoice) do |request, **|
      expect(request).to have_attributes(merchant_id:, kind: :INVOICE_KIND_INVOICE, created_by: "")
      expect(request.idempotency.key).to eq("plan")
      expect(request.draft).to have_attributes(note: "Thanks", due_days: 21, due_on: "", part_payments: true, remind: true,
                                               deposit_minor: 0)
      plan, pots = request.draft.lines.to_a
      expect(plan).to have_attributes(quantity: "2.5", price_minor: 16_000, tax_rate_id: "")
      expect(pots).to have_attributes(quantity: "1", price_minor: 0, tax_rate_id: "none")
    end
  end

  it "takes lines from a form too" do
    allow(invoices).to receive(:create_invoice).and_return(answer)
    post "/v1/invoices", params: { kind: "quote", customer_name: "Ada", lines: { "0" => { name: "Plan", price: "100" } } },
                         headers: auth_headers
    expect(invoices).to have_received(:create_invoice)
      .with(satisfy { it.kind == :INVOICE_KIND_QUOTE && it.draft.lines.first.price_minor == 100 }, anything)
  end

  it "refuses what it cannot read" do
    [{ lines: "x" }, { lines: [{ name: "x" }] }, { lines: ["x"] }, { kind: "bill" }, { remind: "maybe" }, { due_days: -4 },
     { deposit: "lots" }].each do |bad|
      post "/v1/invoices", params: { customer_name: "Ada", **bad }, headers: auth_headers, as: :json
      expect(response).to have_http_status(:bad_request), bad.inspect
    end
  end

  it "changes only what is sent on a draft" do
    allow(invoices).to receive_messages(get_invoice: answer(status: :INVOICE_STATUS_DRAFT, note: "Old"), update_invoice: answer)
    post "/v1/invoices/#{id}", params: { note: "New" }, headers: auth_headers
    expect(invoices).to have_received(:update_invoice) do |request, **|
      expect(request.draft).to have_attributes(note: "New", customer_name: "Ada Lowe", due_on: "2027-01-31")
      expect(request.draft.lines.first).to have_attributes(name: "Plan", quantity: "2.5", price_minor: 16_000)
    end
  end

  it "moves the due date of one that was sent" do
    allow(invoices).to receive_messages(get_invoice: answer, reschedule_invoice: answer(due_on: "2027-02-28"))
    post "/v1/invoices/#{id}", params: { due_on: "2027-02-28" }, headers: auth_headers
    expect(json).to include("due_on" => "2027-02-28", "url" => "http://localhost:3000/i/k7m2p9xq4rt8w3hn5cbz")
    expect(invoices).to have_received(:reschedule_invoice)
      .with(having_attributes(due_on: "2027-02-28", has_remind?: false), anything)
  end

  it "sends, reminds, cancels and discards" do
    sign_in_as(:support)
    allow(invoices).to receive_messages(get_invoice: answer, send_invoice: answer, remind_invoice: answer, cancel_invoice: answer,
                                        discard_invoice: PB::DiscardInvoiceResponse.new)
    post "/v1/invoices/#{id}/send", params: { email: false }, headers: session_headers
    expect(invoices).to have_received(:send_invoice).with(having_attributes(merchant_id:, id:, without_email: true), anything)
    %w[remind cancel discard].each do |action|
      post "/v1/invoices/#{id}/#{action}", headers: session_headers
      expect(response).to have_http_status(:ok)
    end
    expect(accounts_stub).to have_received(:record_audit_event).with(having_attributes(action: "invoice.sent"), anything)
  end

  it "records and removes money taken another way" do
    paid = PB::InvoicePayment.new(id: "99999999-9999-4999-8999-999999999999", amount_minor: 5_000, method: "BANK_TRANSFER",
                                  paid_at: "2027-01-02", by_hand: true)
    allow(invoices).to receive_messages(record_invoice_payment: answer(payments: [paid]), remove_invoice_payment: answer)
    post "/v1/invoices/#{id}/payments", params: { amount: 5_000, method: "bank_transfer" }, headers: auth_headers
    expect(json["payments"]).to eq([{ "id" => paid.id, "order" => nil, "amount" => 5_000, "method" => "bank_transfer",
                                      "paid_at" => "2027-01-02", "amount_refunded" => 0 }])
    post "/v1/invoices/#{id}/payments", params: { amount: 5_000, method: "shells" }, headers: auth_headers
    expect(response).to have_http_status(:bad_request)
    post "/v1/invoices/#{id}/payments/#{paid.id}/remove", headers: auth_headers
    expect(invoices).to have_received(:remove_invoice_payment).with(having_attributes(payment_id: paid.id), anything)
  end

  it "lists one kind, and says why something was refused" do
    allow(invoices).to receive(:list_invoices).and_return(PB::ListInvoicesResponse.new(invoices: [invoice], has_more: true))
    get "/v1/invoices?status=overdue&search=ada&limit=1", headers: auth_headers
    expect(json).to include("has_more" => true, "data" => [include("number" => "INV-0042")])
    expect(invoices).to have_received(:list_invoices)
      .with(having_attributes(filter: "overdue", search: "ada", limit: 1, kind: :INVOICE_KIND_INVOICE), anything)

    allow(invoices).to receive(:remind_invoice).and_raise(grpc_error(GRPC::FailedPrecondition, "wait",
                                                                     "invoice_reminded_recently"))
    post "/v1/invoices/#{id}/remind", headers: auth_headers
    expect([response.status, json.dig("error", "code")]).to eq([409, "invoice_reminded_recently"])
  end

  it "shows the dashboard what is owed, and keeps the shop's settings" do
    sign_in_as(:support)
    usd = ->(minor) { PB::Money.new(amount_minor: minor, currency: "USD") }
    allow(invoices).to receive_messages(
      get_invoice_summary: PB::InvoiceSummary.new(unpaid_count: 2, unpaid: usd[500], overdue: usd[0], collected: usd[9]),
      set_invoice_settings: PB::InvoiceSettings.new(address: "2 Lane", due_days: 7)
    )
    get "/invoicing/summary", headers: session_headers
    expect(json).to include("unpaid" => { "count" => 2, "amount" => 500, "currency" => "usd" })
    get "/invoicing/settings", headers: session_headers
    expect(json).to eq("address" => "1 Lane", "note" => "Thanks", "due_days" => 21, "remind" => true, "today" => "2027-01-05")
    post "/invoicing/settings", params: { address: "2 Lane", note: "", due_days: 7, remind: false }, headers: session_headers
    expect(json).to include("address" => "2 Lane", "due_days" => 7, "remind" => false)
    get "/invoicing/summary", headers: auth_headers
    expect(response).to have_http_status(:unauthorized)
  end

  describe "in the shared demo" do
    around do |example|
      ENV["JWALLET_SHARED_DEMO"] = "1"
      example.run
    ensure
      ENV.delete("JWALLET_SHARED_DEMO")
    end

    it "lets a visitor bill nobody but an invented customer, and touch no other invoice" do
      sign_in_as(:owner)
      allow(invoices).to receive_messages(create_invoice: answer, get_invoice: answer, send_invoice: answer)
      post "/v1/invoices", params: { customer_name: "Rude", customer_email: "real@person.example", note: "Rude",
                                     lines: [{ name: "Rude", price: 9_000_000 }] * 9 }, headers: session_headers, as: :json
      expect(invoices).to have_received(:create_invoice) do |request, **|
        expect(request.draft).to have_attributes(customer_name: SharedDemo::Invoices::CUSTOMER, customer_email: "", note: "")
        expect(request.draft.lines.map(&:name).uniq).to eq([SharedDemo::Invoices::ITEM])
        expect(request.draft.lines.sum(&:price_minor)).to be <= SharedDemo::MAX_AMOUNT
      end
      post "/v1/invoices/#{id}/send", headers: session_headers
      expect(response).to have_http_status(:forbidden)

      allow(invoices).to receive(:get_invoice).and_return(answer(customer_name: SharedDemo::Invoices::CUSTOMER))
      post "/v1/invoices/#{id}/send", params: { email: true }, headers: session_headers
      expect(response).to have_http_status(:ok)
      expect(invoices).to have_received(:send_invoice).with(having_attributes(without_email: true), anything)
    end

    it "saves a visitor's own draft in our words, and leaves other drafts alone" do
      sign_in_as(:owner)
      allow(invoices).to receive_messages(get_invoice: answer(status: :INVOICE_STATUS_DRAFT), update_invoice: answer,
                                          discard_invoice: answer)
      ["", "/discard"].each do |path|
        post "/v1/invoices/#{id}#{path}", params: { note: "Rude" }, headers: session_headers, as: :json
        expect(response).to have_http_status(:forbidden)
      end

      own = answer(status: :INVOICE_STATUS_DRAFT, customer_name: SharedDemo::Invoices::CUSTOMER)
      allow(invoices).to receive(:get_invoice).and_return(own)
      post "/v1/invoices/#{id}", params: { customer_name: "Rude", note: "Rude" }, headers: session_headers, as: :json
      expect(response).to have_http_status(:ok)
      expect(invoices).to have_received(:update_invoice).once do |request, **|
        expect(request.draft).to have_attributes(customer_name: SharedDemo::Invoices::CUSTOMER, note: "")
      end
    end
  end
end
