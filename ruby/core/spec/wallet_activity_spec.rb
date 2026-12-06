# frozen_string_literal: true

require "jwallet/core/wallet_service"

RSpec.describe Wallet::History, :db do
  def v1 = Jwallet::Core::V1
  def service = Jwallet::Core::WalletService.new(db:)

  let(:merchant) { new_merchant }
  let(:alice) { new_wallet(balance: 10_000) }
  let(:bob) { new_wallet }

  def pay(amount, reference: "")
    order_id = Orders.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: merchant, intent: "CAPTURE",
                                 amount: usd(amount), merchant_reference: reference).fetch("id")
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id:, wallet_id: alice)
    order_id
  end

  def send_money(amount)
    Wallet.transfer(db, actor: "spec", key: SecureRandom.uuid, from_wallet_id: alice, to_wallet_id: bob, amount: usd(amount))
  end

  it "lists every movement newest first, explained" do
    order_id = pay(1_850, reference: "INV-1042")
    send_money(500)
    Refunds.create_for_order(db, actor: "spec", key: SecureRandom.uuid, order_id:, amount: usd(350))

    entries = Wallet.activity(db, wallet_id: alice).entries
    expect(entries.map(&:kind)).to eq(%i[refund transfer_sent order_payment test_funds])
    expect(entries.map { |e| e.amount.amount_minor }).to eq([350, -500, -1_850, 10_000])
    expect(entries[2]).to have_attributes(order_id:, order_reference: "INV-1042", merchant_name: "Spec Shop")
    expect(entries[0].order_id).to eq(order_id)
    expect(entries[1].counterparty_owner_id).to eq(owner_of(bob))

    received = Wallet.activity(db, wallet_id: bob).entries.first
    expect(received).to have_attributes(kind: :transfer_received, counterparty_owner_id: owner_of(alice))
    expect(received.amount).to eq(usd(500))
  end

  def pay_by_card(amount, buyer_id:, status: "succeeded")
    order_id = Orders.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: merchant, intent: "CAPTURE",
                                 amount: usd(amount)).fetch("id")
    attempt = Payments::CardPayments.start(db, actor: "spec", key: SecureRandom.uuid, order_id:, buyer_id:,
                                               payment_method_id: "pm_#{SecureRandom.hex(6)}")
    intent = { "id" => "pi_#{attempt['attempt_id'].delete('-')[0, 24]}", "object" => "payment_intent", "amount" => amount,
               "currency" => "usd", "status" => status, "amount_capturable" => 0,
               "amount_received" => status == "succeeded" ? amount : 0, "capture_method" => "automatic",
               "latest_charge" => "ch_#{SecureRandom.hex(4)}", "client_secret" => "pi_secret",
               "last_payment_error" => status == "succeeded" ? nil : { "code" => "card_declined", "message" => "declined" },
               "metadata" => { "jwallet_attempt_id" => attempt["attempt_id"], "jwallet_order_id" => order_id } }
    Payments::CardPayments.apply_payment_intent(db, attempt_id: attempt["attempt_id"], payment_intent: intent, source: "api")
    order_id
  end

  it "lists the owner's card purchases without touching the balance" do
    owner = owner_of(alice)
    order_id = pay_by_card(4_200, buyer_id: owner)
    pay_by_card(999, buyer_id: owner, status: "requires_payment_method")
    pay_by_card(500, buyer_id: owner_of(bob))

    first = Wallet.activity(db, wallet_id: alice).entries.first
    expect(first).to have_attributes(kind: :card_payment, order_id:, merchant_name: "Spec Shop", journal_id: nil)
    expect(first.amount).to eq(usd(-4_200))
    expect(Wallet.activity(db, wallet_id: alice).entries.map(&:kind)).to eq(%i[card_payment test_funds])
    expect(balance_of(alice)).to eq(10_000)
  end

  it "lists refunds of the owner's card payments, pending until Stripe confirms" do
    order_id = pay_by_card(4_200, buyer_id: owner_of(alice))
    Refunds.create_for_order(db, actor: "spec", key: SecureRandom.uuid, order_id:, amount: usd(1_200))

    first = Wallet.activity(db, wallet_id: alice).entries.first
    expect(first).to have_attributes(kind: :card_refund, order_id:, merchant_name: "Spec Shop", pending: true, journal_id: nil)
    expect(first.amount).to eq(usd(1_200))
    expect(balance_of(alice)).to eq(10_000)
  end

  it "names the other buyer by email when they have an account" do
    address = "bob-#{SecureRandom.hex(4)}@example.com"
    db[Sequel[:identity][:buyer_accounts]].insert(buyer_id: owner_of(bob), email: address)
    send_money(250)

    expect(Wallet.activity(db, wallet_id: alice).entries.first).to have_attributes(kind: :transfer_sent,
                                                                                   counterparty_email: address)
    expect(service.list_activity(v1::ListActivityRequest.new(wallet_id: alice), nil).entries.first.counterparty_email)
      .to eq(address)
  end

  it "pages with a cursor without gaps or repeats" do
    4.times { send_money(100) }
    first = Wallet.activity(db, wallet_id: alice, limit: 2)
    second = Wallet.activity(db, wallet_id: alice, limit: 2, cursor: first.next_cursor)
    third = Wallet.activity(db, wallet_id: alice, limit: 2, cursor: second.next_cursor)

    ids = [first, second, third].flat_map { |page| page.entries.map(&:id) }
    expect(ids.size).to eq(5)
    expect(ids.uniq.size).to eq(5)
    expect(third.next_cursor).to be_nil
  end

  it "rejects a bad cursor, a bad limit and an unknown wallet" do
    expect { Wallet.activity(db, wallet_id: alice, cursor: "nope") }.to raise_error(Wallet::InvalidRequest)
    expect { Wallet.activity(db, wallet_id: alice, limit: 101) }.to raise_error(Wallet::InvalidRequest)
    expect { Wallet.activity(db, wallet_id: SecureRandom.uuid) }.to raise_error(Wallet::NotFound)
  end

  it "serves the statement over gRPC" do
    pay(700)
    response = service.list_activity(v1::ListActivityRequest.new(wallet_id: alice, limit: 1), nil)

    entry = response.entries.first
    expect(entry.kind).to eq(:ACTIVITY_KIND_ORDER_PAYMENT)
    expect(entry.amount).to eq(v1::Money.new(amount_minor: -700, currency: "USD"))
    expect(entry.merchant_name).to eq("Spec Shop")
    expect(entry.created_at.seconds).to be_within(60).of(Time.now.to_i)
    expect(response.next_cursor).not_to be_empty
    expect { service.list_activity(v1::ListActivityRequest.new(wallet_id: alice, cursor: "x"), nil) }
      .to raise_error(GRPC::InvalidArgument)
  end
end
