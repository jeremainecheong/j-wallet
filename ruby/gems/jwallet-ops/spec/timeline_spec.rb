# frozen_string_literal: true

RSpec.describe Jwallet::Ops::Queries::Timeline, :db do
  let(:timeline) { described_class.new(ops_db) }
  let(:shop) { insert(:onboarding, :merchants, name: "Ops spec merchant") }
  let(:buyer) { uuid }
  let(:friend) { uuid }
  let(:wallet) { wallet_of(buyer) }
  let(:start) { Time.at(Time.now.to_i) - 86_400 }

  # Rows spec data points at may stay behind, like the ledger's: every id is random.
  def insert(schema, table, id: uuid, **)
    admin[Sequel[schema][table]].insert(id:, **)
    id
  end

  def wallet_of(owner_id)
    insert(:wallet, :wallets, owner_id:, currency: "USD", ledger_account_id: ledger_account(owner_type: "wallet"))
  end

  def at(minutes) = start + (minutes * 60)
  def money_moved = journal(reference_type: "spec", reference_id: uuid, entries: [])

  def order(minutes, amount: 1_000, reference: "Table 4", status: "COMPLETED")
    insert(:orders, :orders, merchant_id: shop, intent: "CAPTURE", amount:, currency: "USD", status:,
                             merchant_reference: reference, created_at: at(minutes))
  end

  def pay_by_wallet(minutes, order_id, **)
    insert(:payments, :payments, order_id:, method: "WALLET", wallet_id: wallet, amount: 1_000, fee: 0, currency: "USD",
                                 status: "SUCCEEDED", journal_id: money_moved, created_at: at(minutes), **)
  end

  def card_attempt(minutes, order_id, status, **)
    insert(:payments, :payment_attempts, order_id:, capture_method: "automatic", amount: 1_000, currency: "USD", status:,
                                         buyer_id: buyer, stripe_payment_method_id: "pm_spec", created_at: at(minutes), **)
  end

  def refund(minutes, order_id, payment_id, **)
    insert(:payments, :refunds, order_id:, payment_id:, merchant_id: shop, amount: 400, currency: "USD", status: "SUCCEEDED",
                                reason: "Arrived cold", journal_id: money_moved, created_at: at(minutes),
                                completed_at: at(minutes), **)
  end

  def types(...) = timeline.call(...).events.map { it[:type] }

  it "tells a buyer's story, newest first, with the shop's name on what they bought" do
    paid = order(1)
    payment = pay_by_wallet(2, paid)
    refunded = refund(3, paid, payment)
    card_attempt(4, order(4, status: "CREATED"), "DECLINED", failure_code: "card_declined")
    insert(:wallet, :transfers, from_wallet_id: wallet, to_wallet_id: wallet_of(friend), amount: 250, currency: "USD",
                                journal_id: money_moved, created_at: at(5))
    insert(:identity, :buyer_restrictions, buyer_id: buyer, product: "send_money", reason: "account_review", note: "Called us",
                                           created_by: uuid, created_at: at(6), lifted_by: uuid, lifted_at: at(7))

    events = timeline.call(kind: "buyer", id: buyer.upcase).events
    expect(events.map { it[:type] }).to eq(%w[allowed stopped transfer_sent card_payment refund wallet_payment])
    allowed, stopped, sent, declined, refund_event, bought = events
    expect([allowed[:status], stopped[:note], sent[:person_id]]).to eq(["send_money", "Called us", friend])
    expect(declined).to include(status: "DECLINED", reason: "card_declined", merchant_name: "Ops spec merchant")
    expect(refund_event).to include(id: refunded, amount: 400, reason: "Arrived cold", order_id: paid)
    expect(bought).to include(order_reference: "Table 4", merchant_id: shop, amount: 1_000)
    expect(types(kind: "buyer", id: friend)).to eq(%w[transfer_received])
  end

  it "keeps what a reward covered apart from the money that moved" do
    paid = order(1)
    payment = pay_by_wallet(2, paid, reward_amount: 300)
    refund(3, paid, payment, reward_amount: 100)

    refunded, bought = timeline.call(kind: "buyer", id: buyer).events
    expect(bought).to include(amount: 700, reward: 300)
    expect(refunded).to include(amount: 300, reward: 100)
    shop_refund, sale = timeline.call(kind: "merchant", id: shop).events
    expect([shop_refund[:amount], shop_refund[:reward], sale[:amount], sale[:reward]]).to eq([300, 100, 1_000, nil])
  end

  it "tells a shop's story, with who paid" do
    first = order(1)
    payment = pay_by_wallet(2, first)
    refund(3, first, payment)
    dispute(merchant_id: shop, payment_id: payment, opened_at: at(4))
    insert(:funds, :payouts, merchant_id: shop, stripe_account_id: "acct_spec", amount: 600, currency: "USD", component_count: 1,
                             journal_id: money_moved, created_at: at(5))
    operator = uuid
    admin[Sequel[:ops][:operators]].insert(id: operator, email: "#{operator}@example.com", name: "Nadia", role: "OPERATOR",
                                           password_salt: Sequel.blob("s"), password_hash: Sequel.blob("h"), totp_secret: "t")
    insert(:onboarding, :restrictions, merchant_id: shop, product: "receive_payouts", reason: "account_review",
                                       created_by: operator, created_at: at(6))

    events = timeline.call(kind: "merchant", id: shop).events
    expect(events.map { it[:type] }).to eq(%w[stopped payout dispute refund order])
    expect(events.first[:actor_name]).to eq("Nadia")
    expect(events.last(3).map { it[:person_id] }.uniq).to eq([buyer])
    { "refunds" => %w[refund], "disputes" => %w[dispute], "payouts" => %w[payout], "account" => %w[stopped],
      "payments" => %w[order] }
      .each do |group, expected|
      expect(types(kind: "merchant", id: shop, group:)).to eq(expected)
    end
  end

  it "pages through everything exactly once, even when it happened at the same moment" do
    ids = Array.new(7) { |i| order(i / 3) }
    seen = []
    cursor = nil
    loop do
      page = timeline.call(kind: "merchant", id: shop, limit: 2, cursor:)
      seen += page.events.map { it[:id] }
      cursor = page.next_cursor or break
    end
    expect(seen).to match_array(ids)
    expect(seen.uniq.size).to eq(7)
  end

  it "answers nothing for a stranger, and refuses a cursor it did not make" do
    expect(timeline.call(kind: "buyer", id: uuid)).to have_attributes(events: [], next_cursor: nil)
    expect(timeline.call(kind: "buyer", id: "nope").events).to eq([])
    ["%%%", Base64.urlsafe_encode64("now|nope"), Base64.urlsafe_encode64("x")].each do |cursor|
      expect { timeline.call(kind: "merchant", id: shop, cursor:) }.to raise_error(ArgumentError, /cursor/)
    end
  end
end
