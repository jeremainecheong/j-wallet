# frozen_string_literal: true

require_relative "support"

RSpec.describe Types::InvoiceType do
  include BuyerGraphqlHelpers

  def v1 = Jwallet::Core::V1

  def invoice(**)
    v1::Invoice.new(code: "k7m2p9xq4rt8w3hn5cbz", kind: :INVOICE_KIND_INVOICE, status: :INVOICE_STATUS_PART_PAID,
                    number: "INV-0042",
                    merchant_name: "Fern & Field",
                    customer_name: "Ada Lowe", currency: "USD", subtotal_minor: 40_000,
                    total_minor: 43_300, paid_minor: 10_000, remaining_minor: 33_300, due_now_minor: 33_300, minimum_minor: 50,
                    lines: [v1::InvoiceLine.new(name: "Plan", quantity: "2.5", price_minor: 16_000, listed_minor: 40_000)],
                    taxes: [v1::TaxAmount.new(name: "Sales tax", percent_ppm: 82_500, amount_minor: 3_300)],
                    payments: [v1::InvoicePayment.new(amount_minor: 10_000, method: "CARD", paid_at: "2027-01-02T10:00:00Z")],
                    issued_on: "2026-12-29", due_on: "2027-01-31", payable: true, **)
  end

  def answer(**) = v1::InvoiceResponse.new(invoice: invoice(**))

  it "shows whoever has the address what they owe" do
    allow(invoices_stub).to receive(:resolve_invoice).and_return(answer)
    query = <<~GRAPHQL
      { invoice(code: "k7m2p9xq4rt8w3hn5cbz") { quote status number merchantName merchantAddress deposit { amountMinor }
          lines { name quantity price { amountMinor } amount { amountMinor } } taxes { name percentPpm amount { amountMinor } }
          remaining { amountMinor } payments { method paidOn amount { amountMinor } } payable payingOrderId } }
    GRAPHQL
    expect(run_graphql(query, buyer_id: nil).dig("data", "invoice")).to eq(
      "quote" => false, "status" => "PART_PAID", "number" => "INV-0042", "merchantName" => "Fern & Field",
      "merchantAddress" => nil,
      "deposit" => nil,
      "lines" => [{ "name" => "Plan", "quantity" => "2.5", "price" => { "amountMinor" => "16000" },
                    "amount" => { "amountMinor" => "40000" } }],
      "taxes" => [{ "name" => "Sales tax", "percentPpm" => 82_500, "amount" => { "amountMinor" => "3300" } }],
      "remaining" => { "amountMinor" => "33300" }, "payable" => true, "payingOrderId" => nil,
      "payments" => [{ "method" => "CARD", "paidOn" => "2027-01-02", "amount" => { "amountMinor" => "10000" } }]
    )
  end

  it "is null where there is none" do
    allow(invoices_stub).to receive(:resolve_invoice).and_raise(GRPC::NotFound)
    expect(run_graphql('{ invoice(code: "x") { number } }', buyer_id: nil)).to eq("data" => { "invoice" => nil })
  end

  def open_order(amount: "33300")
    run_graphql("mutation { openInvoiceOrder(input: { code: \"k7m2p9xq4rt8w3hn5cbz\", amountMinor: \"#{amount}\" }) " \
                "{ order { id } errors { code message } } }", buyer_id: nil).dig("data", "openInvoiceOrder")
  end

  it "opens the order to pay, and explains a refusal" do
    allow(invoices_stub).to receive(:open_invoice_order).and_return(v1::OpenInvoiceOrderResponse.new(order: order_proto))
    expect(open_order).to eq("order" => { "id" => BuyerGraphqlHelpers::ORDER_ID }, "errors" => [])
    expect(open_order(amount: "0")["errors"].first["code"]).to eq("INVALID")
    { GRPC::NotFound => "NOT_FOUND", GRPC::InvalidArgument => "INVALID", GRPC::Unavailable => "RETRY" }.each do |error, code|
      allow(invoices_stub).to receive(:open_invoice_order).and_raise(error)
      expect(open_order["errors"].first["code"]).to eq(code)
    end
    allow(invoices_stub).to receive(:open_invoice_order).and_raise(refused("invoice_paid", "no"))
    expect(open_order["errors"].first).to include("code" => "NOT_PAYABLE", "message" => /already paid/)
  end

  it "answers a quote" do
    allow(invoices_stub).to receive_messages(accept_quote: answer, decline_quote: answer(status: :INVOICE_STATUS_DECLINED))
    accepted = run_graphql('mutation { acceptQuote(input: { code: "x", name: "Ada" }) { invoice { code } errors { code } } }',
                           buyer_id: nil)
    expect(accepted.dig("data", "acceptQuote")).to eq("invoice" => { "code" => "k7m2p9xq4rt8w3hn5cbz" }, "errors" => [])
    declined = run_graphql('mutation { declineQuote(input: { code: "x" }) { invoice { status } errors { code } } }',
                           buyer_id: nil)
    expect(declined.dig("data", "declineQuote", "invoice")).to eq("status" => "DECLINED")
  end
end
