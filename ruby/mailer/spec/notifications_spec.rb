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

  describe "a gift card" do
    let(:order_id) { paid_order(wallet(buyer_id)).first }

    def sold(**words)
      db_order = admin_db[Sequel[:orders][:orders]].where(id: order_id)
      db_order.update(prepaid_kind: "GIFT_CARD")
      id = SecureRandom.uuid
      insert(:prepaid, :credits, id:, merchant_id:, kind: "GIFT_CARD", currency: "USD", paid: 2_500, value: 2_500, order_id:)
      insert(:gifts, :cards, credit_id: id, merchant_id:, order_id:, last4: "wxyz", **words)
      insert(:gifts, :codes, credit_id: id, code: "code#{id[0, 8]}wxyz")
      event("order.completed", order: { id: order_id })
    end

    it "goes to whoever it is for, and the link to whoever bought it, once" do
      paid = sold(to_email: "ana@example.com", from_name: "Theo", message: "Enjoy")
      2.times { notify(paid) }
      expect(queued.map { it.slice(:template, :recipient) })
        .to contain_exactly({ template: "receipt", recipient: email }, { template: "gift_card_bought", recipient: email },
                            { template: "gift_card", recipient: "ana@example.com" })
      card = queued.find { it[:template] == "gift_card" }
      expect(card[:data]).to include("from_name" => "Theo", "message" => "Enjoy", "amount_minor" => 2_500)
      expect(card[:data]).not_to have_key("code")
    end

    it "goes only to the buyer who shares it themselves" do
      notify(sold)
      expect(queued.map { it[:template] }).to contain_exactly("receipt", "gift_card_bought")
    end
  end

  describe "an order placed ahead" do
    let(:order_id) { paid_order(wallet(buyer_id)).first }

    before { insert(:orders, :stores, merchant_id:, slug: "shop-#{merchant_id[0, 8]}", address: "1 Elm St", pickup_note: "Ring") }

    def ahead(**row)
      SecureRandom.uuid.tap do |id|
        insert(:orders, :store_orders, id:, order_id:, merchant_id:, code: "code#{id[0, 6]}", number: "K47", customer: "Ines",
                                       lines: "[]", asap: true, pickup_at: Time.now, prep_minutes: 5, **row)
      end
    end

    it "is ready once, for whoever the customer said" do
      id = ahead(stage: "READY", buyer_id:)
      2.times { notify(event("store_order.ready", store_order_id: id)) }
      expect(queued).to contain_exactly(include(template: "order_ready", recipient: email, category: "pickups"))
      expect(queued.first[:data]).to include("number" => "K47", "address" => "1 Elm St", "pickup_note" => "Ring")
    end

    it "is cancelled for a guest who left an address, and for nobody else" do
      expect(notify(event("store_order.cancelled", store_order_id: ahead(email: "guest@example.com")))).to eq(1)
      expect(queued.first).to include(template: "order_cancelled", recipient: "guest@example.com", data: include("guest" => true))
      admin_db[Sequel[:orders][:store_orders]].where(order_id:).update(email: nil)
      id = db[Sequel[:orders][:store_orders]].where(order_id:).get(:id)
      expect(notify(event("store_order.ready", store_order_id: id))).to eq(0)
    end

    it "has its number on the receipt" do
      ahead(buyer_id:)
      notify(event("order.completed", order: { id: order_id }))
      expect(queued.first[:data]).to include("pickup_number" => "K47", "pickup_code" => start_with("code"))
    end
  end

  it "says when a pot reaches its goal, once for each goal" do
    wallet_id = wallet(buyer_id)
    id = SecureRandom.uuid
    account = ledger_row(:ledger_accounts, owner_type: "wallet", owner_id: id, purpose: "pot", currency: "USD")
    insert(:wallet, :pots, id:, wallet_id:, ledger_account_id: account, name: "Lisbon", currency: "USD", goal: 5_000)
    [5_000, 5_000, 8_000].each do |goal_minor|
      notify(event("wallet.pot.goal_reached", pot_id: id, wallet_id:, goal_minor:, currency: "USD"))
    end
    expect(queued.map { it[:data]["amount_minor"] }).to eq([5_000, 8_000])
    expect(queued.first).to include(template: "pot_goal_reached", recipient: email, data: include("pot" => "Lisbon"))
  end

  it "warns and explains about planned payments, once for each date" do
    wallet_id = wallet(buyer_id)
    friend = SecureRandom.uuid
    insert(:identity, :buyer_accounts, buyer_id: friend, email: "#{friend}@example.com")
    id = SecureRandom.uuid
    insert(:wallet, :schedules, id:, wallet_id:, to_wallet_id: wallet(friend), amount: 45_000, currency: "USD", note: "Rent",
                                every: "MONTH", first_on: "2027-01-01", next_on: "2027-01-01", next_at: Time.now,
                                time_zone: "UTC")
    about = { schedule_id: id, wallet_id:, due_on: "2027-01-01", amount_minor: 45_000, currency: "USD" }
    2.times { notify(event("wallet.schedule.short", free_minor: 1_000, **about)) }
    notify(event("wallet.schedule.missed", why: "There was not enough in your balance", paused: true, **about))
    expect(queued.map { [it[:template], it[:recipient], it[:data]["destination"]] })
      .to eq([["planned_payment_short", email, "#{friend}@example.com"],
              ["planned_payment_missed", email, "#{friend}@example.com"]])
  end

  it "tells about a budget once for each line crossed in a month" do
    insert(:wallet, :budgets, id: (id = SecureRandom.uuid), wallet_id: wallet(buyer_id), merchant_id:, amount: 6_000,
                              time_zone: "UTC")
    about = { budget_id: id, month: "2027-01", budget_minor: 6_000, spent_minor: 6_100, currency: "USD" }
    [80, 80, 100].each { notify(event("wallet.budget.reached", level: it, **about)) }
    expect(queued.map { [it[:template], it[:data]["shop"], it[:data]["level"]] })
      .to eq([["budget_reached", "Kinfolk Coffee", 80], ["budget_reached", "Kinfolk Coffee", 100]])
    expect(notify(event("wallet.budget.reached", level: 80, **about, budget_id: SecureRandom.uuid))).to eq(0)
  end

  it "sends the buyer one receipt per order, however often the event arrives" do
    order_id, = paid_order(wallet(buyer_id))
    3.times { notify(event("order.completed", merchant_id:, order: { id: order_id })) }
    expect(queued.size).to eq(1)
    expect(queued.first).to include(template: "receipt", recipient: email, owner: "buyer:#{buyer_id}")
    expect(queued.first[:data]).to include("merchant" => "Kinfolk Coffee", "amount_minor" => 2_500,
                                           "payments" => [include("method" => "WALLET")])
  end

  it "adds up the tax on a receipt by rate" do
    order_id, = paid_order(wallet(buyer_id))
    admin_db[Sequel[:onboarding][:merchants]].where(id: merchant_id).update(tax_number: "M-1")
    [["Bun", 1_000, 80], ["Bun again", 1_000, 81], ["Beans", 500, 0]].each_with_index do |(name, amount, tax), position|
      insert(:orders, :order_lines, order_id:, position:, merchant_id:, kind: "SALE", name:, quantity: 1, amount:, tax:,
                                    **(tax.zero? ? {} : { tax_rate_id: SecureRandom.uuid, tax_name: "GST", tax_ppm: 90_000 }))
    end
    notify(event("order.completed", merchant_id:, order: { id: order_id }))
    expect(queued.first[:data]).to include("tax_number" => "M-1",
                                           "taxes" => [{ "name" => "GST", "percent_ppm" => 90_000, "amount_minor" => 161 }])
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

  describe "money requests" do
    let(:friend) { "friend-#{buyer_id[0, 8]}@example.com" }
    let(:ask_id) do
      SecureRandom.uuid.tap do |id|
        insert(:wallet, :asks, id:, requester_id: buyer_id, currency: "USD", total: 3_000, note: "Taxi")
      end
    end

    def request(payer_email = friend, **row)
      SecureRandom.uuid.tap do |id|
        insert(:wallet, :money_requests, id:, ask_id:, requester_id: buyer_id, payer_email:, amount: 1_500, currency: "USD",
                                         expires_at: Time.now + 86_400, **row)
      end
    end

    it "asks someone without an account, and reminds them once per reminder" do
      id = request
      2.times { notify(event("wallet.request.created", request_id: id)) }
      [1, 1, 2].each { |reminder| notify(event("wallet.request.reminded", request_id: id, reminder:)) }
      expect(queued.map { it[:template] }).to eq(%w[money_requested request_reminder request_reminder])
      expect(queued.first).to include(recipient: friend, owner: nil)
      expect(queued.first[:data]).to include("requester" => email, "note" => "Taxi", "amount_minor" => 1_500, "new_here" => true)
    end

    it "stays quiet once a request was answered, or when the asker is blocked" do
      answered = request(status: "CANCELED", resolved_at: Time.now)
      blocked = request("other-#{friend}")
      insert(:wallet, :request_blocks, email: "other-#{friend}", requester_id: buyer_id)
      [answered, blocked].each { notify(event("wallet.request.created", request_id: it)) }
      expect(queue.count).to eq(0)
    end

    it "respects the choice of someone who turned these off" do
      payer = SecureRandom.uuid
      insert(:identity, :buyer_accounts, buyer_id: payer, email: friend)
      insert(:integration, :email_preferences, owner: "buyer:#{payer}", category: "requests", enabled: false)
      notify(event("wallet.request.created", request_id: request))
      expect(queue.count).to eq(0)
    end

    it "tells the asker who declined" do
      notify(event("wallet.request.declined", request_id: request(status: "DECLINED", resolved_at: Time.now)))
      expect(queued.first).to include(template: "request_declined", recipient: email)
      expect(queued.first[:data]).to include("counterparty" => friend)
    end

    it "says what the money was for and how many have paid" do
      from, to = [SecureRandom.uuid, buyer_id].map { wallet(it) }
      transfer_id = SecureRandom.uuid
      journal_id = ledger_row(:journals, kind: "p2p_transfer", reference_type: "wallet.transfer", reference_id: transfer_id)
      insert(:wallet, :transfers, id: transfer_id, from_wallet_id: from, to_wallet_id: to, amount: 1_500, currency: "USD",
                                  journal_id:)
      request(status: "PAID", resolved_at: Time.now, transfer_id:)
      request("other-#{friend}")
      request("no-#{friend}", status: "DECLINED", resolved_at: Time.now)
      notify(event("wallet.transfer.completed", transfer_id:, from_wallet_id: from, to_wallet_id: to, amount_minor: 1_500,
                                                currency: "USD"))
      expect(queued.first[:data]).to include("note" => "Taxi", "paid" => 1, "asked" => 2)
    end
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

  it "tells the shop when an instant payout slows down, and always when its bank account changes" do
    insert(:onboarding, :people, id: SecureRandom.uuid, merchant_id:, relationship: "representative", first_name: "Mei",
                                 last_name: "Tan", email: "mei@kinfolk.example")
    notify(event("payout.updated", payout_id: SecureRandom.uuid, merchant_id:, amount_minor: 9_850, currency: "USD",
                                   method: "standard", fee_minor: 0, waived_fee_minor: 150, failure_code: "declined"))
    change = { merchant_id:, bank_name: "First Bank", last4: "1111" }
    2.times { notify(event("merchant.payout_account_updated", changed_at: "2026-12-29T08:30:00Z", **change)) }
    notify(event("merchant.payout_account_updated", changed_at: "2026-12-29T09:30:00Z", **change))
    expect(queued.map { it[:template] }).to eq(%w[payout_slower payout_account_changed payout_account_changed])
    expect(queued.first[:data]).to include("waived_fee_minor" => 150)
    expect(queued.last[:data]).to include("last4" => "1111", "merchant" => "Kinfolk Coffee")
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

  it "tells a shop when an invoice is paid through jwallet and when a quote is answered" do
    insert(:onboarding, :people, id: SecureRandom.uuid, merchant_id:, relationship: "representative", first_name: "Mei",
                                 last_name: "Tan", email: "mei@kinfolk.example")
    invoice = { id: SecureRandom.uuid, number: "INV-0001", customer_name: "Ada", currency: "usd", total: 5_000,
                amount_remaining: 2_000 }
    notify(event("invoice.part_paid", merchant_id:, invoice:, amount: 3_000, order_id: SecureRandom.uuid))
    notify(event("invoice.part_paid", merchant_id:, invoice:, amount: 3_000))
    2.times { notify(event("quote.declined", merchant_id:, invoice: { **invoice, number: "QUO-0001", status: "declined" })) }
    expect(queued.map { it[:template] }).to eq(%w[customer_paid_invoice quote_answered])
    expect(queued.first[:data]).to include("amount_minor" => 3_000, "remaining_minor" => 2_000, "currency" => "USD")
    expect(queued.last[:data]).to include("accepted" => false, "amount_minor" => 5_000)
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
