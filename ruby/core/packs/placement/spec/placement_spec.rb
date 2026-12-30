# frozen_string_literal: true

require "jwallet/core/orders_service"
require "jwallet/core/refunds_service"
require "jwallet/core/funds_service"

# Runs against two separate clusters: DATABASE_URL and SECOND_DATABASE_URL.
RSpec.describe Placement, :db do
  before { skip "SECOND_DATABASE_URL is not set (test/move/README.md)" if ENV["SECOND_DATABASE_URL"].to_s.empty? }

  let(:home) { db }
  let(:second) { Placement::Clusters.others.first.db }
  let(:merchant) { new_merchant(fee_bps: 290) }
  let(:caretaker) { described_class.caretaker(home, merchant, cluster: "second") }
  let(:actor) { "merchant:#{merchant}" }

  after { caretaker.stop unless Placement::Clusters.alone? }

  def order(amount, key: SecureRandom.uuid)
    described_class.write(home, merchant_id: merchant) do |cluster|
      Orders.create(cluster.db, actor:, key:, merchant_id: merchant, intent: "CAPTURE", amount: usd(amount)).fetch("id")
    end
  end

  def pay(order_id, wallet_id, key: SecureRandom.uuid, **)
    described_class.pay_with_wallet(home, actor: "buyer", key:, order_id:, wallet_id:, **)
  end

  def refund(order_id, amount = nil, key: SecureRandom.uuid)
    described_class.refund(home, order_id:) do |there|
      Refunds.create_for_order(there, actor:, key:, order_id:, amount: amount && usd(amount))
    end
  end

  def bring_to(name)
    deadline = Time.now + 20
    caretaker.tick(name) until Placement::Gate.new(home, merchant).live&.name == name || Time.now > deadline
    expect(Placement::Gate.new(home, merchant).live&.name).to eq(name)
  end

  # Compares every row, once the copy has caught up.
  def expect_same_books
    deadline = Time.now + 10
    sleep 0.2 while (wrong = described_class.differences(home, merchant)).any? && Time.now < deadline
    expect(wrong.fetch(:rows, {})).to eq({})
  end

  def pending = described_class.read(home, merchant_id: merchant) { Funds.merchant_pending_balance(it.db, merchant, "USD") }

  it "moves a shop there and back, and pays and refunds on both sides" do
    wallet = new_wallet(balance: 10_000)
    pay(order(1_000), wallet)
    bring_to("second")

    away = order(2_000)
    result = pay(away, wallet)
    expect(result).to include("order_id" => away, "fee_minor" => 58)
    expect(second[Payments::TABLE].where(id: result["payment_id"]).count).to eq(1)
    expect(balance_of(wallet)).to eq(7_000)
    refund(away, 500)
    expect(balance_of(wallet)).to eq(7_500)
    expect(pending).to eq(1_000 - 29 + 2_000 - 58 - 500)
    expect_same_books

    bring_to("home")
    expect(pending).to eq(2_413)
    refund(away)
    expect(balance_of(wallet)).to eq(9_000)
    expect_same_books
  end

  it "gives nobody an answer from a copy, also not in a group" do
    wallet = new_wallet(balance: 5_000)
    paid = order(1_000)
    open = order(700)
    pay(paid, wallet)
    bring_to("second")

    # At home only copies are left. "It is paid already" would be final.
    [paid, open].each do |id|
      request = { actor: "buyer", key: "copy-#{id}", order_id: id, wallet_id: wallet }
      expect { Payments.pay_with_wallet(home, **request) }.to raise_error(Merchants::Elsewhere)
      expect(home[Idempotency::TABLE].where(idem_key: "copy-#{id}").count).to eq(0)
    end
    expect do
      Orders.create(home, actor:, key: "copy", merchant_id: merchant, intent: "CAPTURE", amount: usd(100))
    end.to raise_error(Merchants::Elsewhere)
  end

  it "gives a repeated request its first answer, wherever the shop is by then" do
    wallet = new_wallet(balance: 5_000)
    at_home = order(1_000, key: "order-1")
    paid = pay(at_home, wallet, key: "k1-#{merchant}")
    bring_to("second")
    expect(order(1_000, key: "order-1")).to eq(at_home)
    expect(pay(at_home, wallet, key: "k1-#{merchant}")).to eq(paid)

    there = order(700)
    paid_there = pay(there, wallet, key: "k2-#{merchant}")
    expect(pay(there, wallet, key: "k2-#{merchant}")).to eq(paid_there)
    back = refund(there, 200, key: "r1")
    bring_to("home")
    expect(pay(there, wallet, key: "k2-#{merchant}")).to eq(paid_there)
    expect(refund(there, 200, key: "r1").map { it["id"] }).to eq(back.map { it["id"] })
    expect(balance_of(wallet)).to eq(5_000 - 1_700 + 200)
  end

  it "refuses what would be refused at home, and gives the money back" do
    bring_to("second")
    poor = new_wallet(balance: 100)
    rich = new_wallet(balance: 5_000)
    id = order(1_000)
    expect { pay(id, poor) }.to raise_error(Ledger::InsufficientFunds)
    pay(id, rich)
    2.times { expect { pay(id, rich, key: "again-#{merchant}") }.to raise_error(Orders::NotPayable) }
    expect { pay(order(500), rich, expected: 400) }.to raise_error(Orders::PriceChanged)
    expect([balance_of(poor), balance_of(rich)]).to eq([100, 4_000])
  end

  it "refunds a sale that the copy at home has not heard of yet" do
    bring_to("second")
    caretaker.stop
    wallet = new_wallet(balance: 5_000)
    id = order(1_000)
    pay(id, wallet)
    refund(id, 300)
    expect(balance_of(wallet)).to eq(4_300)
    expect(home[Idempotency::TABLE].where(actor:, operation: "payments.refund_order").all).to eq([])
  end

  it "answers every call about an order from where it is" do
    bring_to("second")
    v1 = Jwallet::Core::V1
    orders, refunds, funds = [Jwallet::Core::OrdersService, Jwallet::Core::RefundsService, Jwallet::Core::FundsService].map { it.new(db:) }
    idempotency = -> { v1::IdempotencyContext.new(actor:, key: SecureRandom.uuid) }
    amount = v1::Money.new(amount_minor: 1_000, currency: "USD")
    order_id = orders.create_order(v1::CreateOrderRequest.new(idempotency: idempotency.call, merchant_id: merchant,
                                                              intent: :ORDER_INTENT_CAPTURE, amount:), nil).order.id
    pay = v1::PayWithWalletRequest.new(idempotency: idempotency.call, order_id:, wallet_id: new_wallet(balance: 2_000))
    expect(orders.pay_with_wallet(pay, nil).order.status).to eq(:ORDER_STATUS_COMPLETED)
    refund = refunds.create_refund(v1::CreateRefundRequest.new(idempotency: idempotency.call, order_id:, amount:), nil).refund
    expect(refunds.get_refund(v1::GetRefundRequest.new(id: refund.id), nil).refund).to eq(refund)
    expect(refunds.list_refunds(v1::ListRefundsRequest.new(order_id:), nil).remaining.amount_minor).to eq(0)
    expect(orders.get_order(v1::GetOrderRequest.new(id: order_id), nil).order.id).to eq(order_id)
    balances = funds.get_merchant_balances(v1::GetMerchantBalancesRequest.new(merchant_id: merchant, currency: "USD"), nil)
    expect(balances.pending.amount_minor).to eq(-29)
  end

  it "pays once when the same request comes many times at once" do
    bring_to("second")
    wallet = new_wallet(balance: 5_000)
    id = order(1_000)
    results = race(6) { pay(id, wallet, key: "same-#{merchant}") }
    expect(results.uniq).to match([an_instance_of(Hash)])
    expect(results.first).to be_a(Hash)
    expect(balance_of(wallet)).to eq(4_000)
  end

  it "keeps rewards right across the move" do
    Rewards.set_program(home, merchant_id: merchant, actor: "spec",
                              terms: { kind: "CASHBACK", currency: "USD", percent_bps: 1_000, min_purchase: 0, expiry_months: 6 })
    wallet = new_wallet(balance: 10_000)
    pay(order(2_000), wallet)
    bring_to("second")
    pay(order(1_000), wallet, reward: 200)
    expect(balance_of(wallet)).to eq(10_000 - 2_000 - 800)
    expect_same_books
    bring_to("home")
    pay(order(80), wallet, reward: 80)
    expect(balance_of(wallet)).to eq(7_200)
  end

  it "settles a payment whose core stopped halfway, as paid or as called off" do
    bring_to("second")
    wallet = new_wallet(balance: 5_000)
    cluster = Placement::Clusters.others.first
    halfway = lambda do |key, id, step|
      dies = Class.new(Placement::Crossing) { define_method(step) { |*| raise Interrupt } }
      expect { dies.start(home, cluster, actor: "buyer", key:, order_id: id, wallet_id: wallet) }.to raise_error(Interrupt)
    end
    paid = order(1_000)
    not_paid = order(700)
    halfway.call("a-#{merchant}", paid, :finish)
    halfway.call("b-#{merchant}", not_paid, :decide)
    expect(balance_of(wallet)).to eq(3_300)

    described_class.sweep(home, older_than: -1)
    expect(balance_of(wallet)).to eq(4_000)
    expect(pay(paid, wallet, key: "a-#{merchant}")).to include("order_id" => paid)
    expect(pay(not_paid, wallet, key: "b-#{merchant}")).to include("order_id" => not_paid)
    expect(balance_of(wallet)).to eq(3_300)
  end

  it "says what keeps a shop from moving" do
    PaymentLinks.create(home, actor:, key: "l", merchant_id: merchant, title: "Mug", pricing: "FIXED", currency: "USD",
                              amount: 500)
    expect { described_class.move(home, merchant_id: merchant, to: "second") }
      .to raise_error(Placement::InvalidRequest, /payment links/)
  end
end
