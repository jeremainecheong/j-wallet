# frozen_string_literal: true

RSpec.describe Invoices, :db do
  let(:merchant) { new_merchant.tap { Tax.save_rate(db, merchant_id: it, name: "Sales tax", percent_ppm: 100_000) } }
  let(:wallet) { new_wallet(balance: 10_000_00) }
  let(:today) { Time.now.utc.to_date }

  def fields(**changes)
    { customer_name: "Ada Lowe", customer_email: "ada@lowe.example",
      lines: [{ name: "Garden plan", quantity: "1", price: 40_000 }], due_on: (today + 14).iso8601, **changes }
  end

  def draft(kind: "INVOICE", shop: merchant, key: SecureRandom.uuid, **)
    fields = fields(**(kind == "QUOTE" ? { due_days: 14 } : {}), **)
    id = described_class.create(db, actor: "spec", key:, merchant_id: shop, kind:, fields:)
    described_class.find!(db, merchant_id: shop, id:)
  end

  def sent(**) = described_class.send_out(db, merchant_id: merchant, id: draft(**)[:id])
  def reload(row) = described_class.find!(db, merchant_id: merchant, id: row[:id])
  def status(row) = described_class.status(reload(row))
  def open_order(row, amount) = Invoices::Customer.open_order(db, code: row[:code], amount:)

  def pay_order(order)
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: order[:id], wallet_id: wallet)
  end

  def pay(row, amount) = pay_order(open_order(row, amount))

  def cash(row, amount, key: SecureRandom.uuid, **)
    Invoices::Elsewhere.record(db, actor: "spec", key:, merchant_id: merchant, id: row[:id], amount:, method: "CASH", **)
  end

  def refused(code) = raise_error(described_class::Refused) { expect(it.code).to eq(code) }

  def events(row)
    db[Sequel[:integration][:outbox]].where(partition_key: row[:id]).order(:created_at).select_map(:event_type)
  end

  def mails(row) = db[Sequel[:integration][:emails]].where(Sequel.like(:dedupe_key, "%/#{row[:id]}")).select_order_map(:template)

  # Moves everything about a sent invoice back in time.
  def age(row, days)
    db[described_class::TABLE].where(id: row[:id]).update(
      sent_at: Sequel.lit("sent_at - ?::INTERVAL", "#{days} days"), due_on: Sequel.lit("due_on - ?::INT", days),
      reminded_at: Sequel.lit("reminded_at - ?::INTERVAL", "#{days} days")
    )
  end

  describe "a draft" do
    it "is made once per key and works out tax and totals" do
      key = SecureRandom.uuid
      row = draft(key:, lines: [{ name: "Labour", quantity: "1.5", price: 3_333 }, { name: "Pots", quantity: "3", price: 250 }])
      expect(draft(key:,
                   lines: [{ name: "Labour", quantity: "1.5", price: 3_333 },
                           { name: "Pots", quantity: "3", price: 250 }])[:id])
        .to eq(row[:id])
      expect(row).to include(number: nil, subtotal: 5_750, tax: 575, total: 6_325)
      expect(row[:lines].map { it.values_at("name", "quantity", "listed", "amount", "tax") })
        .to eq([["Labour", "1.5", 5_000, 5_500, 500], ["Pots", "3", 750, 825, 75]])
      expect(described_class.status(row)).to eq("DRAFT")
    end

    it "refuses what makes no sense" do
      line = { name: "Plan", quantity: "1", price: 40_000 }
      bad_lines = [{ name: "" }, { quantity: "0" }, { quantity: "-1" }, { quantity: "1.234" }, { price: -5 }, { price: 10 },
                   { price: 99_999_999 }]
      bad = [*bad_lines.map { { lines: [line.merge(it)] } }, { lines: [] }, { lines: [line] * 101 },
             { customer_name: " " }, { customer_email: "ada" }, { due_on: "soon" },
             { deposit: 44_000 }, { deposit: 43_990 }, { deposit: 10 }, { deposit: -500 }, { note: "x" * 1_001 }]
      bad.each { |change| expect { draft(**change) }.to raise_error(described_class::InvalidRequest), change.inspect }
      expect { draft(kind: "QUOTE", due_days: 900) }.to raise_error(described_class::InvalidRequest)
    end

    it "can be rewritten and dropped, and has no address yet" do
      row = draft
      changed = described_class.update(db, merchant_id: merchant, id: row[:id],
                                           fields: fields(customer_name: "Ada\u202E Lowe\n", deposit: 5_000))
      expect(changed).to include(customer_name: "Ada Lowe", deposit: 5_000)
      expect { Invoices::Customer.resolve(db, code: row[:code]) }.to raise_error(described_class::NotFound)
      expect { open_order(row, 44_000) }.to raise_error(described_class::NotFound)
      described_class.discard(db, merchant_id: merchant, id: row[:id])
      expect { reload(row) }.to raise_error(described_class::NotFound)
    end

    it "belongs to one shop" do
      row = draft
      other = new_merchant
      expect { described_class.find!(db, merchant_id: other, id: row[:id]) }.to raise_error(described_class::NotFound)
      %i[send_out cancel discard].each do |action|
        expect do
          described_class.public_send(action, db, merchant_id: other, id: row[:id])
        end.to raise_error(described_class::NotFound)
      end
      expect(described_class.list(db, merchant_id: other).first).to be_empty
    end
  end

  describe "sending" do
    it "numbers it, mails it once and fixes what it says" do
      first = sent
      second = described_class.send_out(db, merchant_id: merchant, id: draft[:id])
      described_class.send_out(db, merchant_id: merchant, id: first[:id])
      expect([first[:number], second[:number], sent(kind: "QUOTE")[:number]]).to eq(%w[INV-0001 INV-0002 QUO-0001])
      expect(first).to include(issued_on: today)
      expect(mails(first)).to eq(["invoice_sent"])
      expect(events(first)).to eq(["invoice.sent"])
      expect do
        described_class.update(db, merchant_id: merchant, id: first[:id], fields: fields)
      end.to refused("invoice_already_sent")
      expect { described_class.discard(db, merchant_id: merchant, id: first[:id]) }.to refused("invoice_already_sent")
    end

    it "leaves no gap in the numbers when many are sent at once" do
      rows = Array.new(8) { draft }
      results = race(8) { |i| described_class.send_out(db, merchant_id: merchant, id: rows[i][:id])[:number] }
      expect(results.sort).to eq((1..8).map { "INV-000#{it}" })
    end

    it "needs an email address unless the shop hands over the link" do
      row = draft(customer_email: "")
      expect { described_class.send_out(db, merchant_id: merchant, id: row[:id]) }.to raise_error(described_class::InvalidRequest)
      expect(described_class.send_out(db, merchant_id: merchant, id: row[:id],
                                          email: false)).to include(number: "INV-0001", next_reminder_at: nil)
      expect(mails(row)).to be_empty
    end

    it "refuses a due date that has passed, and too many in one day" do
      expect { sent(due_on: (today - 2).iso8601) }.to raise_error(described_class::InvalidRequest)
      stub_const("Invoices::MAX_SENT_PER_DAY", 1)
      sent
      expect { sent }.to refused("invoice_limit_reached")
    end
  end

  describe "paying" do
    it "is paid in full by an ordinary order" do
      row = sent
      expect(Invoices::Customer.resolve(db, code: row[:code].upcase)).to include(id: row[:id])
      expect(status(row)).to eq("VIEWED")
      order = open_order(row, 44_000)
      expect(order).to include(invoice_id: row[:id], amount: 44_000, merchant_reference: "Invoice INV-0001")
      expect(open_order(row, 44_000)[:id]).to eq(order[:id])
      pay_order(order)
      paid = reload(row)
      expect(paid).to include(paid: 44_000, next_reminder_at: nil, order_id: nil)
      expect(paid[:orders]).to match([a_hash_including(id: order[:id], amount: 44_000, method: "BALANCE", refunded: 0)])
      expect(described_class.status(paid)).to eq("PAID")
      expect(events(row)).to eq(["invoice.sent", "invoice.paid"])
      expect { open_order(row, 44_000) }.to refused("invoice_paid")
    end

    it "takes no discount code: the shop wrote down what is owed" do
      Discounts.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: merchant,
                           terms: { code: "SPRING20", kind: "PERCENT", currency: "USD", percent_bps: 2_000, min_spend: 0 })
      order = open_order(sent, 44_000)
      expect { Discounts.apply(db, order_id: order[:id], code: "SPRING20", buyer_id: nil) }
        .to raise_error(Discounts::Refused) { expect(it.code).to eq("discount_unknown") }
    end

    it "asks for the deposit first, then the rest" do
      row = sent(deposit: 10_000)
      expect(described_class.due_now(row)).to eq(10_000)
      expect { open_order(row, 9_000) }.to raise_error(described_class::InvalidRequest)
      expect(open_order(row, 10_000)[:merchant_reference]).to eq("Invoice INV-0001, deposit")
      pay(row, 10_000)
      expect(status(row)).to eq("PART_PAID")
      expect(described_class.due_now(reload(row))).to eq(34_000)
      pay(row, 34_000)
      expect(status(row)).to eq("PAID")
      expect(events(row)).to eq(["invoice.sent", "invoice.part_paid", "invoice.paid"])
    end

    it "takes any part when the shop allows it, but never leaves a rest nobody can pay" do
      row = sent(part_payments: true)
      [49, 43_951, 43_999, 44_001, 0, -5].each do |amount|
        expect { open_order(row, amount) }.to raise_error(described_class::InvalidRequest), amount.to_s
      end
      [50, 12_345].each { pay(row, it) }
      expect(reload(row)).to include(paid: 12_395)
      pay(row, 31_605)
      expect(status(row)).to eq("PAID")
    end

    it "never lets two people pay it twice" do
      row = sent
      wallets = Array.new(4) { new_wallet(balance: 50_000) }
      race(4) do |i|
        order = open_order(row, 44_000)
        Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: order[:id], wallet_id: wallets[i])
      end
      expect(reload(row)).to include(paid: 44_000)
      expect(wallets.sum { balance_of(it) }).to eq((4 * 50_000) - 44_000)
    end

    it "keeps one payable order when the customer changes their mind, and none during a card payment" do
      row = sent(part_payments: true)
      first = open_order(row, 10_000)
      second = open_order(row, 20_000)
      expect(Orders.find!(db, first[:id])[:status]).to eq("VOIDED")
      attempt = Payments::CardPayments.start(db, actor: "spec", key: SecureRandom.uuid, order_id: second[:id],
                                                 payment_method_id: "pm_card_visa")
      expect(status(row)).to eq("PAYING")
      expect { open_order(row, 10_000) }.to refused("invoice_paying")
      expect { described_class.cancel(db, merchant_id: merchant, id: row[:id]) }.to refused("invoice_paying")
      expect { cash(row, 100) }.to refused("invoice_paying")
      Payments::CardPayments.fail(db, attempt_id: attempt.fetch("attempt_id"), code: "card_declined", message: "No")
      expect(status(row)).to eq("SENT")
    end

    it "shows a refund without asking for the money again" do
      row = sent
      payment = pay(row, 44_000)
      Refunds.create(db, actor: "spec", key: SecureRandom.uuid, payment_id: payment.fetch("payment_id"), amount: usd(4_000))
      expect(reload(row)).to include(refunded: 4_000, paid: 44_000)
      expect(status(row)).to eq("PAID")
      expect(described_class.list(db, merchant_id: merchant).first.first).to include(refunded: 4_000)
    end
  end

  describe "money taken elsewhere" do
    it "counts once per key, and can be taken back" do
      row = sent
      waiting = open_order(row, 44_000)
      key = SecureRandom.uuid
      2.times { cash(row, 14_000, key:) }
      expect(Orders.find!(db, waiting[:id])[:status]).to eq("VOIDED")
      expect(reload(row)).to include(paid: 0, paid_elsewhere: 14_000)
      expect { cash(row, 30_001) }.to raise_error(described_class::InvalidRequest)
      paid = cash(row, 30_000)
      expect(described_class.status(paid)).to eq("PAID")
      undone = Invoices::Elsewhere.remove(db, merchant_id: merchant, id: row[:id], payment_id: paid[:elsewhere].last[:id])
      expect(described_class.status(undone)).to eq("PART_PAID")
      expect(undone[:next_reminder_at]).not_to be_nil
    end

    it "refuses a day that has not come, other methods, and drafts" do
      row = sent
      expect { cash(row, 100, paid_on: (today + 1).iso8601) }.to raise_error(described_class::InvalidRequest)
      expect { cash(draft, 100) }.to refused("invoice_not_sent")
      expect { cash(sent(kind: "QUOTE"), 100) }.to raise_error(described_class::InvalidRequest)
    end
  end

  describe "cancelling" do
    it "stops payment, keeps the number and what was paid" do
      row = sent(part_payments: true)
      pay(row, 10_000)
      order = open_order(row, 34_000)
      described_class.cancel(db, merchant_id: merchant, id: row[:id])
      expect(reload(row)).to include(number: "INV-0001", paid: 10_000, next_reminder_at: nil)
      expect(status(row)).to eq("CANCELLED")
      expect { pay_order(order) }.to raise_error(Orders::NotPayable)
      expect { open_order(row, 34_000) }.to refused("invoice_cancelled")
      expect(events(row).last).to eq("invoice.cancelled")
    end

    it "refuses a draft and a paid one" do
      expect { described_class.cancel(db, merchant_id: merchant, id: draft[:id]) }.to refused("invoice_not_sent")
      row = sent
      pay(row, 44_000)
      expect { described_class.cancel(db, merchant_id: merchant, id: row[:id]) }.to refused("invoice_paid")
    end

    it "and paying at the same moment ends in exactly one of them" do
      row = sent
      order = open_order(row, 44_000)
      race(2) { |i| i.zero? ? pay_order(order) : described_class.cancel(db, merchant_id: merchant, id: row[:id]) }
      expect([status(row), reload(row)[:paid]]).to eq(["PAID", 44_000]).or eq(["CANCELLED", 0])
    end
  end

  describe "quotes" do
    it "becomes an invoice for the same thing once, however often it is accepted" do
      quote = sent(kind: "QUOTE", deposit: 10_000, due_days: 7)
      expect(mails(quote)).to eq(["quote_sent"])
      made = race(3) { Invoices::Customer.accept(db, code: quote[:code], name: "Ada Lowe")[:id] }.uniq
      expect(made.size).to eq(1)
      invoice = described_class.find!(db, merchant_id: merchant, id: made.first)
      expect(invoice).to include(kind: "INVOICE", number: "INV-0001", total: 44_000, deposit: 10_000, quote_id: quote[:id],
                                 due_on: today + 7)
      expect(invoice[:lines]).to eq(quote[:lines])
      expect(reload(quote)).to include(answered_by: "Ada Lowe")
      expect(status(quote)).to eq("ACCEPTED")
      expect(described_class.counterpart(db, reload(quote))).to include(invoice_id: invoice[:id], invoice_code: invoice[:code])
      expect(events(quote)).to eq(["quote.sent", "quote.accepted"])
      pay(invoice, 10_000)
    end

    it "can be declined, expires, and cannot be paid" do
      quote = sent(kind: "QUOTE")
      expect { open_order(quote, 44_000) }.to raise_error(described_class::NotFound)
      expect { Invoices::Customer.accept(db, code: quote[:code], name: " ") }.to raise_error(described_class::InvalidRequest)
      2.times { Invoices::Customer.decline(db, code: quote[:code]) }
      expect { Invoices::Customer.accept(db, code: quote[:code], name: "Ada") }.to refused("invoice_declined")

      late = sent(kind: "QUOTE")
      age(late, 20)
      expect(status(late)).to eq("EXPIRED")
      expect { Invoices::Customer.accept(db, code: late[:code], name: "Ada") }.to refused("invoice_expired")
    end
  end

  describe "the list and the summary" do
    it "filters, searches and pages" do
      waiting = draft(customer_name: "Bo 100%")
      late = sent(customer_name: "Cy Marsh")
      age(late, 20)
      paid = sent
      pay(paid, 44_000)
      cancelled = sent
      described_class.cancel(db, merchant_id: merchant, id: cancelled[:id])
      found = ->(**by) { described_class.list(db, merchant_id: merchant, **by).first.map { it[:id] } }
      expect(found.call).to eq([cancelled, paid, late, waiting].map { it[:id] })
      { "draft" => waiting, "unpaid" => late, "overdue" => late, "paid" => paid, "cancelled" => cancelled }.each do |filter, row|
        expect(found.call(filter:)).to eq([row[:id]]), filter
      end
      expect(found.call(search: "100%")).to eq([waiting[:id]])
      expect(found.call(search: "inv-0001")).to eq([late[:id]])
      expect(described_class.list(db, merchant_id: merchant, limit: 3).last).to be(true)
      expect(found.call(limit: 2, starting_after: paid[:id])).to eq([late[:id], waiting[:id]])
    end

    it "adds up what is owed and what came in" do
      late = sent(part_payments: true)
      pay(late, 4_000)
      age(late, 20)
      cash(sent, 5_000)
      expect(described_class.summary(db, merchant_id: merchant))
        .to eq(unpaid: { count: 2, amount: 79_000 }, overdue: { count: 1, amount: 40_000 },
               collected: { count: 2, amount: 9_000 })
    end
  end

  it "remembers what new invoices start with" do
    expect(described_class.settings(db, merchant_id: merchant)).to include(due_days: 14, remind: true, today:)
    2.times do
      described_class.save_settings(db, merchant_id: merchant, address: "1 Lane\n\n Town ", note: "Thanks", due_days: 30,
                                        remind: false)
    end
    expect(described_class.settings(db, merchant_id: merchant)).to include(address: "1 Lane\nTown", due_days: 30, remind: false)
  end
end
