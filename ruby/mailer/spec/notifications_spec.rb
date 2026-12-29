# frozen_string_literal: true

require "karafka/testing/rspec/helpers"
require_relative "spec_helper"
require_relative "../karafka"

RSpec.describe Jwallet::Mailer::Notifications, :db do
  include Karafka::Testing::RSpec::Helpers

  let(:buyer_id) { SecureRandom.uuid }
  let(:email) { "#{buyer_id[0, 8]}@example.com" }
  let(:merchant_id) { SecureRandom.uuid }

  before do
    insert(:identity, :buyer_accounts, buyer_id:, email:)
    insert(:onboarding, :merchants, id: merchant_id, name: "Kinfolk Coffee")
  end

  def insert(schema, table, **row) = admin_db[Sequel[schema][table]].insert(row)

  def event(type, created_at: Time.now, **payload)
    { "event_id" => SecureRandom.uuid, "event_type" => type, "payload" => JSON.parse(JSON.generate(payload)),
      "created_at" => created_at.utc.iso8601 }
  end

  def notify(event) = described_class.new(db).call(event)

  def queued = queue.order(:created_at).all.map { it.merge(data: JSON.parse(it[:data])) }

  # A ledger account and journal, which wallets and payments must point at.
  def ledger_row(table, **row)
    id = SecureRandom.uuid
    insert(:ledger, table, id:, **row)
    id
  end

  def wallet(owner_id)
    id = SecureRandom.uuid
    account = ledger_row(:ledger_accounts, owner_type: "wallet", owner_id: id, purpose: "available", currency: "USD")
    insert(:wallet, :wallets, id:, owner_id:, currency: "USD", ledger_account_id: account)
    id
  end

  def paid_order(wallet_id)
    order_id = SecureRandom.uuid
    payment_id = SecureRandom.uuid
    insert(:orders, :orders, id: order_id, merchant_id:, intent: "CAPTURE", amount: 2_500, currency: "USD",
                             status: "COMPLETED", merchant_reference: "INV-7", completed_at: Time.now)
    journal_id = ledger_row(:journals, kind: "wallet_payment", reference_type: "payments.payment", reference_id: payment_id)
    insert(:payments, :payments, id: payment_id, order_id:, method: "WALLET", wallet_id:, amount: 2_500, fee: 0, currency: "USD",
                                 status: "SUCCEEDED", journal_id:)
    [order_id, payment_id]
  end

  it "sends the buyer one receipt per order, however often the event arrives" do
    order_id, = paid_order(wallet(buyer_id))
    3.times { notify(event("order.completed", merchant_id:, order: { id: order_id })) }
    expect(queued.size).to eq(1)
    expect(queued.first).to include(template: "receipt", recipient: email, owner: "buyer:#{buyer_id}")
    expect(queued.first[:data]).to include("merchant" => "Kinfolk Coffee", "amount_minor" => 2_500,
                                           "payments" => [include("method" => "WALLET")])
  end

  it "leaves what a reward covered out of what was paid" do
    order_id, payment_id = paid_order(wallet(buyer_id))
    admin_db[Sequel[:payments][:payments]].where(id: payment_id).update(reward_amount: 450)
    notify(event("order.completed", merchant_id:, order: { id: order_id }))
    expect(queued.first[:data]).to include("amount_minor" => 2_050, "reward_minor" => 450,
                                           "payments" => [include("amount_minor" => 2_050)])
  end

  it "sends a guest's receipt and refund to the address they left, without pointing them to a wallet" do
    order_id, payment_id = paid_order(wallet(buyer_id))
    attempt_id = SecureRandom.uuid
    insert(:payments, :payment_attempts, id: attempt_id, order_id:, capture_method: "automatic", amount: 2_500, currency: "USD",
                                         stripe_payment_method_id: "pm_card_visa", receipt_email: "Ada@post.example")
    admin_db[Sequel[:payments][:payments]].where(id: payment_id)
                                          .update(method: "CARD", wallet_id: nil, payment_attempt_id: attempt_id)

    notify(event("order.completed", merchant_id:, order: { id: order_id }))
    notify(event("refund.succeeded", refund_id: SecureRandom.uuid, payment_id:, order_id:, amount_minor: 500, currency: "USD"))
    expect(queued.map { it.values_at(:template, :recipient, :owner) })
      .to contain_exactly(["receipt", "ada@post.example", nil], ["refund", "ada@post.example", nil])
    queued.each do |sent|
      content = Jwallet::Mailer::Templates.content(sent[:template], sent[:data], web_base_url: "https://jwallet.example")
      expect(content.blocks.map(&:first)).not_to include(:button)
    end
  end

  it "tells the buyer about a refund" do
    order_id, payment_id = paid_order(wallet(buyer_id))
    notify(event("refund.succeeded", refund_id: SecureRandom.uuid, payment_id:, order_id:, amount_minor: 500, currency: "USD"))
    expect(queued.first).to include(template: "refund", recipient: email)
  end

  it "writes to both sides of a transfer, skipping guests" do
    guest = wallet(SecureRandom.uuid)
    mine = wallet(buyer_id)
    notify(event("wallet.transfer.completed", transfer_id: SecureRandom.uuid, from_wallet_id: guest, to_wallet_id: mine,
                                              amount_minor: 900, currency: "USD"))
    expect(queued.map { it.values_at(:template, :recipient) }).to eq([["money_received", email]])
    expect(queued.first[:data]["counterparty"]).to eq("A sandbox guest")
  end

  it "writes to the shop's representative about payouts and disputes" do
    insert(:onboarding, :people, id: SecureRandom.uuid, merchant_id:, relationship: "representative", first_name: "Mei",
                                 last_name: "Tan", email: "Mei@kinfolk.example")
    money = { merchant_id:, amount_minor: 9_900, currency: "USD" }
    notify(event("payout.paid", payout_id: SecureRandom.uuid, **money))
    notify(event("payout.failed", payout_id: SecureRandom.uuid, **money))
    notify(event("dispute.created", dispute_id: SecureRandom.uuid, reason: "fraudulent", evidence_due_by: nil, **money))
    notify(event("dispute.closed", dispute_id: SecureRandom.uuid, disposition: "LOST", **money))
    expect(queued.map { it[:template] }).to contain_exactly("payout_paid", "payout_failed", "dispute_opened", "dispute_closed")
    expect(queued.map { it[:recipient] }.uniq).to eq(["mei@kinfolk.example"])
  end

  it "writes to a shop's owners and admins once it has a team" do
    organisation_id = SecureRandom.uuid
    people = %w[OWNER ADMIN VIEWER].to_h { [it, SecureRandom.uuid] }
    people.each { |role, id| insert(:accounts, :users, id:, email: "#{role.downcase}-#{id}@example.com") }
    insert(:accounts, :organisations, id: organisation_id, name: "Kinfolk", created_by: people["OWNER"])
    people.each { |role, user_id| insert(:accounts, :memberships, organisation_id:, user_id:, role:) }
    admin_db[Sequel[:onboarding][:merchants]].where(id: merchant_id).update(organisation_id:)
    notify(event("payout.paid", payout_id: SecureRandom.uuid, merchant_id:, amount_minor: 9_900, currency: "USD"))
    expect(queued.map { it[:recipient][/\A[a-z]+/] }).to contain_exactly("owner", "admin")
  end

  it "sends a shop its plan's receipts, and says once when its card is refused" do
    insert(:onboarding, :people, id: SecureRandom.uuid, merchant_id:, relationship: "representative", first_name: "Mei",
                                 last_name: "Tan", email: "mei@kinfolk.example")
    account = { account_id: SecureRandom.uuid, billing_merchant_id: merchant_id }
    notify(event("billing.invoice_paid", invoice_id: "in_#{merchant_id}", number: "JW-1", amount_minor: 4_900, currency: "USD",
                                         **account))
    2.times { notify(event("billing.payment_failed", plan_name: "Growth", period_start: "2027-01-01T00:00:00Z", **account)) }
    expect(queued.map { it[:template] }).to eq(%w[invoice_paid billing_failed])
    expect(queued.first[:data]).to include("merchant" => "Kinfolk Coffee", "amount_minor" => 4_900)
  end

  it "stays quiet about old events and ones nobody needs an email for" do
    order_id, = paid_order(wallet(buyer_id))
    expect(notify(event("order.completed", created_at: Time.now - 90_000, order: { id: order_id }))).to eq(0)
    expect(notify(event("order.created", order: { id: order_id }))).to eq(0)
    expect(queue.count).to eq(0)
  end

  describe Jwallet::Mailer::OutboxConsumer do
    subject(:consumer) { karafka.consumer_for("jwallet.payments.v1") }

    it "skips messages it cannot read and keeps going" do
      order_id, = paid_order(wallet(buyer_id))
      karafka.produce("not json")
      karafka.produce(JSON.generate(event("order.completed", order: { id: SecureRandom.uuid })))
      karafka.produce(JSON.generate(event("order.completed", order: { id: order_id })))
      consumer.consume
      expect(queued.map { it[:dedupe_key] }).to eq(["receipt/#{order_id}"])
    end
  end
end
