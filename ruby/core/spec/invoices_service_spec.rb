# frozen_string_literal: true

require "jwallet/core/invoices_service"

RSpec.describe Jwallet::Core::InvoicesService, :db do
  subject(:invoices) { described_class.new(db:) }

  let(:merchant_id) { new_merchant.tap { Tax.save_rate(db, merchant_id: it, name: "Sales tax", percent_ppm: 100_000) } }
  let(:today) { Time.now.utc.to_date }

  def v1 = Jwallet::Core::V1
  def idem = v1::IdempotencyContext.new(actor: "spec", key: SecureRandom.uuid)

  def line = v1::InvoiceLine.new(name: "Plan", quantity: "2", price_minor: 5_000)

  def words(**)
    v1::InvoiceDraft.new(customer_name: "Ada Lowe", customer_email: "ada@lowe.example", due_on: (today + 14).iso8601,
                         remind: true, due_days: 14, lines: [line], **)
  end

  def ask(call, request, **) = invoices.public_send(call, v1.const_get(request).new(**), nil)
  def on(invoice) = { merchant_id:, id: invoice.id }

  def create(kind: :INVOICE_KIND_INVOICE, **)
    ask(:create_invoice, :CreateInvoiceRequest, idempotency: idem, merchant_id:, kind:, draft: words(**)).invoice
  end

  def sent(**) = ask(:send_invoice, :SendInvoiceRequest, **on(create(**))).invoice

  def pay(invoice, amount_minor)
    order = ask(:open_invoice_order, :OpenInvoiceOrderRequest, code: invoice.code, amount_minor:).order
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: order.id,
                                 wallet_id: new_wallet(balance: 50_000))
    order
  end

  it "writes, changes, sends and lists an invoice" do
    draft = create
    expect(draft).to have_attributes(status: :INVOICE_STATUS_DRAFT, number: "", subtotal_minor: 10_000, tax_minor: 1_000,
                                     total_minor: 11_000, remaining_minor: 11_000)
    expect(draft.lines.first).to have_attributes(quantity: "2", price_minor: 5_000, listed_minor: 10_000, amount_minor: 11_000)
    changed = ask(:update_invoice, :UpdateInvoiceRequest, **on(draft), draft: words(deposit_minor: 2_000)).invoice
    expect(changed).to have_attributes(deposit_minor: 2_000, due_now_minor: 2_000)
    done = ask(:send_invoice, :SendInvoiceRequest, **on(draft)).invoice
    expect(done).to have_attributes(status: :INVOICE_STATUS_SENT, number: "INV-0001", issued_on: today.iso8601)
    expect(done.next_reminder_at).not_to be_nil
    list = ask(:list_invoices, :ListInvoicesRequest, merchant_id:)
    expect(list.invoices.map(&:id)).to eq([draft.id])
    later = ask(:reschedule_invoice, :RescheduleInvoiceRequest, **on(draft), due_on: (today + 30).iso8601).invoice
    expect(later).to have_attributes(due_on: (today + 30).iso8601, remind: true)
    expect(ask(:cancel_invoice, :CancelInvoiceRequest, **on(draft)).invoice.status).to eq(:INVOICE_STATUS_CANCELLED)
    other = create
    ask(:discard_invoice, :DiscardInvoiceRequest, **on(other))
    expect { ask(:get_invoice, :GetInvoiceRequest, **on(other)) }.to raise_error(GRPC::NotFound)
  end

  it "shows the customer the shop, and not what is only the shop's business" do
    ask(:set_invoice_settings, :SetInvoiceSettingsRequest, merchant_id:,
                                                           settings: { address: "1 Lane", note: "", due_days: 30, remind: true })
    expect(ask(:get_invoice_settings, :GetInvoiceSettingsRequest,
               merchant_id:)).to have_attributes(address: "1 Lane", due_days: 30)
    invoice = sent
    seen = ask(:resolve_invoice, :ResolveInvoiceRequest, code: invoice.code).invoice
    expect(seen).to have_attributes(merchant_name: "Spec Shop", merchant_address: "1 Lane", payable: true, minimum_minor: 50,
                                    next_reminder_at: nil, viewed_at: nil, paying_order_id: "")
    expect(ask(:get_invoice, :GetInvoiceRequest, **on(invoice)).invoice).to have_attributes(status: :INVOICE_STATUS_VIEWED)
  end

  it "takes money online and by hand, and adds it up" do
    invoice = sent(part_payments: true)
    order = pay(invoice, 4_000)
    expect(order.invoice_id).to eq(invoice.id)
    paid = ask(:record_invoice_payment, :RecordInvoicePaymentRequest, idempotency: idem, **on(invoice), amount_minor: 7_000,
                                                                      method: "CASH").invoice
    expect(paid).to have_attributes(status: :INVOICE_STATUS_PAID, paid_minor: 11_000, remaining_minor: 0)
    payments = paid.payments.map { [it["method"], it.amount_minor, it.by_hand] }
    expect(payments).to contain_exactly(["BALANCE", 4_000, false], ["CASH", 7_000, true])
    sums = ask(:get_invoice_summary, :GetInvoiceSummaryRequest, merchant_id:)
    expect(sums).to have_attributes(unpaid_count: 0, collected_count: 2,
                                    collected: v1::Money.new(amount_minor: 11_000, currency: "USD"))
    record = paid.payments.find(&:by_hand)
    undone = ask(:remove_invoice_payment, :RemoveInvoicePaymentRequest, **on(invoice), payment_id: record.id).invoice
    expect(undone).to have_attributes(status: :INVOICE_STATUS_PART_PAID, remaining_minor: 7_000)
  end

  it "turns an accepted quote into an invoice both sides can find" do
    quote = sent(kind: :INVOICE_KIND_QUOTE)
    invoice = ask(:accept_quote, :AcceptQuoteRequest, code: quote.code, name: "Ada Lowe").invoice
    expect(invoice).to have_attributes(kind: :INVOICE_KIND_INVOICE, number: "INV-0001", quote_id: quote.id)
    seen = ask(:resolve_invoice, :ResolveInvoiceRequest, code: quote.code).invoice
    expect(seen).to have_attributes(status: :INVOICE_STATUS_ACCEPTED, invoice_code: invoice.code, answered_by: "Ada Lowe")
    expect(ask(:decline_quote, :DeclineQuoteRequest, code: sent(kind: :INVOICE_KIND_QUOTE).code).invoice.status)
      .to eq(:INVOICE_STATUS_DECLINED)
  end

  it "answers with codes edge_api can act on" do
    expect { ask(:resolve_invoice, :ResolveInvoiceRequest, code: "nope") }.to raise_error(GRPC::NotFound)
    invoice = sent
    expect { ask(:open_invoice_order, :OpenInvoiceOrderRequest, code: invoice.code, amount_minor: 1) }.to raise_error(GRPC::InvalidArgument)
    expect { ask(:remind_invoice, :RemindInvoiceRequest, **on(invoice)) }
      .to raise_error(GRPC::FailedPrecondition) { expect(it.metadata["error-code"]).to eq("invoice_reminded_recently") }
    expect(ask(:run_invoice_reminders, :RunInvoiceRemindersRequest).count).to be >= 0
  end
end
