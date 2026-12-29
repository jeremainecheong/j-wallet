# frozen_string_literal: true

RSpec.describe Invoices::Reminders, :db do
  let(:merchant) { new_merchant.tap { Tax.save_rate(db, merchant_id: it, name: "Sales tax", percent_ppm: 100_000) } }
  let(:today) { Time.now.utc.to_date }

  def sent(due_in: 14, kind: "INVOICE", **more)
    fields = { customer_name: "Ada", customer_email: "ada@lowe.example", due_on: (today + due_in).iso8601, due_days: 14,
               lines: [{ name: "Plan", quantity: "1", price: 10_000 }], part_payments: true, **more }
    id = Invoices.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: merchant, kind:, fields:)
    Invoices.send_out(db, merchant_id: merchant, id:)
  end

  def reload(row) = Invoices.find!(db, merchant_id: merchant, id: row[:id])
  def planned(row) = reload(row)[:next_reminder_at]&.utc
  def mails(row) = db[Sequel[:integration][:emails]].where(Sequel.like(:dedupe_key, "invoice_reminder/%/#{row[:id]}")).count
  def nine(day) = Time.utc(day.year, day.month, day.day, 9)

  # Lets time pass for this invoice, up to when its next reminder is due.
  def wait_until_due(row)
    days = (planned(row).to_date - today).to_i
    db[Invoices::TABLE].where(id: row[:id]).update(
      sent_at: Sequel.lit("sent_at - ?::INTERVAL", "#{days} days"), due_on: Sequel.lit("due_on - ?::INT", days),
      reminded_at: Sequel.lit("reminded_at - ?::INTERVAL", "#{days} days"), next_reminder_at: Time.now - 60
    )
  end

  def pay(row, amount)
    order = Invoices::Customer.open_order(db, code: row[:code], amount:)
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: order[:id],
                                 wallet_id: new_wallet(balance: 50_000))
  end

  def run = described_class.run(db, limit: 10_000)

  it "is planned for nine in the morning where the shop is" do
    expect(planned(sent)).to eq(nine(today + 11))
    db[Merchants::TABLE].where(id: merchant).update(time_zone: "Asia/Singapore")
    expect(planned(sent)).to be_within(86_400).of(nine(today + 11) - (8 * 3_600))
  end

  it "asks five times and then stops" do
    row = sent
    5.times do |i|
      wait_until_due(row)
      race(3) { run }
      expect(mails(row)).to eq(i + 1)
    end
    expect(reload(row)).to include(reminders: 5, next_reminder_at: nil)
  end

  it "stops once paid or cancelled, and stays quiet after a refund" do
    paid = sent
    pay(paid, 11_000)
    expect(planned(paid)).to be_nil

    refunded = sent
    payment = pay(refunded, 5_000)
    Refunds.create(db, actor: "spec", key: SecureRandom.uuid, payment_id: payment.fetch("payment_id"), amount: usd(5_000))
    wait_until_due(refunded)
    run
    expect(mails(refunded)).to eq(0)
  end

  it "follows a changed date, and can be switched off" do
    row = sent
    moved = Invoices.reschedule(db, merchant_id: merchant, id: row[:id], due_on: (today + 30).iso8601)
    expect(moved[:next_reminder_at].utc).to eq(nine(today + 27))
    expect(Invoices.reschedule(db, merchant_id: merchant, id: row[:id], remind: false)[:next_reminder_at]).to be_nil
  end

  it "lets the shop ask again itself, once a day" do
    row = sent
    ask = -> { described_class.send_now(db, merchant_id: merchant, id: row[:id]) }
    expect(&ask).to raise_error(Invoices::Refused) { expect(it.code).to eq("invoice_reminded_recently") }
    db[Invoices::TABLE].where(id: row[:id]).update(sent_at: Time.now - 90_000)
    ask.call
    expect(mails(row)).to eq(1)
    expect(&ask).to raise_error(Invoices::Refused)
  end
end
