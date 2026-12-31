# frozen_string_literal: true

require "json"

# Payments::PaymentGroup is called directly here, so that it is known who is in a group with whom.
RSpec.describe "Payments that share a transaction", :db do
  let(:merchant) { new_merchant(fee_bps: 290) }
  let(:wallet) { new_wallet(balance: 10_000) }

  def request(order_id, wallet_id: wallet, key: SecureRandom.uuid, expected: nil)
    Payments::PaymentGroup::Request.new(actor: "spec", key:, order_id:, wallet_id:, expected:, origin: Risk::NOWHERE,
                                        traceparent: nil)
  end

  def pay(*requests) = Payments::PaymentGroup.new(db).call(requests)

  def alone(request)
    Payments::WalletPayment.new(db).call(**request.to_h.slice(:actor, :key, :order_id, :wallet_id, :expected), reward: 0)
  end

  def paid = be_a(Payments::PaymentGroup::Paid)
  def status(order_id) = Orders.find!(db, order_id)[:status]
  def payments_of(order_id) = db[Payments::TABLE].where(order_id:).count
  def keys(key) = db[Idempotency::TABLE].where(actor: "spec", idem_key: key).select_map(:status)

  def cashback(shop, percent_bps: 1_000)
    Rewards.set_program(db, merchant_id: shop, actor: "spec",
                            terms: { kind: "CASHBACK", currency: "USD", percent_bps:, min_purchase: 0, expiry_months: 1 })
  end

  # Everything one payment wrote, with its own ids replaced by what they are.
  def written(order_id)
    order = Orders.find!(db, order_id)
    payment = db[Payments::TABLE].where(order_id:).first
    names = { order_id => :order, order[:merchant_id] => :shop, payment[:id] => :payment, payment[:wallet_id] => :wallet,
              payment[:journal_id] => :journal }
    plain = ->(value) { value.is_a?(Hash) ? value.transform_values(&plain) : names.fetch(value, value) }
    [order.except(:created_at, :completed_at), { completed: !order[:completed_at].nil? }, payment.except(:created_at),
     *journals(payment[:id]), *events(order_id)].map(&plain)
  end

  def journals(payment_id)
    db[Ledger::JOURNALS].where(reference_type: "payments.payment", reference_id: payment_id).order(:kind).all.map do |journal|
      { **journal.slice(:kind, :reference_id, :reverses_journal_id),
        postings: db[Ledger::POSTINGS].where(journal_id: journal[:id]).order(:amount).select_map(%i[amount currency]) }
    end
  end

  def events(order_id)
    db[Jwallet::Shared::Outbox::TABLE].where(partition_key: order_id).order(:event_type).all.map do |event|
      payload = JSON.parse(event[:payload])
      { **event.slice(:topic, :event_type, :schema_version),
        payload: payload.merge("order" => payload["order"]&.except("created")) }
    end
  end

  it "writes for each payment exactly what a payment by itself writes" do
    shop = new_merchant(fee_bps: 290)
    cashback(shop)
    single, *grouped = Array.new(4) { new_order(shop, 1_250) }
    alone(request(single, wallet_id: new_wallet(balance: 5_000)))
    answers = pay(*grouped.map { request(it, wallet_id: new_wallet(balance: 5_000)) })

    expect(answers).to all(paid)
    expect(grouped.map { written(it) }).to all(eq(written(single)))
  end

  it "keeps every journal balanced and every balance equal to its postings" do
    wallets = Array.new(5) { new_wallet(balance: 3_000) }
    answers = pay(*Array.new(20) { request(new_order(merchant, 100 + it), wallet_id: wallets[it % 5]) })
    expect(journal_sums(answers.map { it.result["journal_id"] })).to all(eq(0))
    spent = Array.new(5) { |n| (0...20).select { it % 5 == n }.sum { 100 + it } }
    expect(wallets.map { balance_of(it) }).to eq(spent.map { 3_000 - it })
    expect(Funds.balances(db, merchant, "USD")[:pending]).to eq(spent.sum - answers.sum { it.result["fee_minor"] })
  end

  it "checks a wallet's payments one after the other, never all against the same balance" do
    orders = [6_000, 5_000, 4_000].map { new_order(merchant, it) }
    first, second, third = pay(*orders.map { request(it) })
    expect([first, third]).to all(paid)
    expect(second).to be_a(Ledger::InsufficientFunds)
    expect(balance_of(wallet)).to eq(0)
    expect(orders.map { status(it) }).to eq(%w[COMPLETED CREATED COMPLETED])
  end

  it "gives each payment its own answer, the same as it would get by itself" do
    frozen = new_wallet(balance: 1_000).tap { db[Wallet::WALLETS].where(id: it).update(status: "FROZEN") }
    suspended = new_merchant
    at_suspended = new_order(suspended, 100)
    db[Merchants::TABLE].where(id: suspended).update(status: "SUSPENDED")
    paid_before = new_order(merchant, 100).tap { alone(request(it)) }
    good = request(new_order(merchant, 100))
    bad = [request(SecureRandom.uuid), request(new_order(merchant, 100), wallet_id: SecureRandom.uuid),
           request(new_order(merchant, 100), wallet_id: frozen),
           request(new_order(merchant, 100), wallet_id: new_wallet(currency: "EUR")),
           request(at_suspended), request(paid_before), request(new_order(merchant, 100), expected: 90),
           request(new_order(merchant, 100, intent: "AUTHORIZE")), request(new_order(merchant, 999_999))]

    answer, *errors = pay(good, *bad)
    expect(answer).to paid
    singly = bad.map { |it| alone(it.with(key: SecureRandom.uuid)) rescue $! } # rubocop:disable Style
    expect(errors.map { [it.class, it.message] }).to eq(singly.map { [it.class, it.message] })
  end

  it "makes a refusal final, and leaves the key of a mistake unused" do
    refused = request(new_order(merchant, 50_000))
    mistaken = request(SecureRandom.uuid)
    pay(refused, mistaken)
    expect([keys(refused.key), keys(mistaken.key)]).to eq([["REFUSED"], []])

    expect(pay(refused).first).to be_a(Ledger::InsufficientFunds)
    expect { alone(refused) }.to raise_error(Ledger::InsufficientFunds)
  end

  it "answers a repeat with the first answer, whichever way either of them went" do
    grouped = request(new_order(merchant, 100))
    first = pay(grouped).first.result
    expect(pay(grouped)).to eq([first])
    expect(alone(grouped)).to eq(first)

    single = request(new_order(merchant, 100))
    first = alone(single)
    expect(pay(single, request(new_order(merchant, 100))).first).to eq(first)
    expect(pay(single.with(order_id: new_order(merchant, 100))).first).to be_a(Idempotency::KeyReused)
    expect(balance_of(wallet)).to eq(9_700)
  end

  it "takes one of two payments with the same key or for the same order" do
    order = new_order(merchant, 100)
    twice = request(order)
    expect(pay(twice, twice.with(traceparent: "copy"), request(order))).to match([paid, :alone, :alone])
    expect(payments_of(order)).to eq(1)
  end

  it "leaves out what needs more than a plain payment" do
    invoiced = new_order(merchant, 100).tap { db[Orders::TABLE].where(id: it).update(prepaid_amount: 40) }
    expect(pay(request(invoiced), request(new_order(merchant, 100)), request("not-an-id"),
               request(new_order(merchant, 100), key: "a\0b"), request(new_order(merchant, 100), key: "\xFF")))
      .to match([:alone, paid, :alone, :alone, :alone])
  end

  it "adds up a buyer's rewards when they pay twice at a shop in one group" do
    shop = new_merchant
    cashback(shop)
    rewards = pay(*Array.new(3) { request(new_order(shop, 1_000)) }).map { it.result["reward"] }
    expect(rewards.map { it["credit"] }).to eq([100, 200, 300])
    member = db[Rewards::MEMBERS].where(merchant_id: shop, buyer_id: owner_of(wallet)).first
    expect(member).to include(credit: 300, visits: 3)
  end

  it "gives each shop's own rewards in a group, and none at a shop without them" do
    shops = [merchant, new_merchant, new_merchant]
    cashback(shops[1])
    cashback(shops[2], percent_bps: 500)
    earned = -> { pay(*shops.map { request(new_order(it, 1_000)) }).map { it.result.dig("reward", "earned") } }

    expect(earned.call).to eq([nil, 100, 50])
    Rewards.end_program(db, merchant_id: shops[1])
    expect(earned.call.map(&:nil?)).to eq([true, true, false])
  end

  it "pays the others when the database will not take one of them" do
    orders = Array.new(5) { new_order(merchant, 100) }
    requests = orders.map { request(it) }
    allow(Idempotency).to receive(:settle_all_sql).and_wrap_original do |original, *args, **options|
      raise Sequel::DatabaseError, "not this one" if options[:answers].any? { it[:key] == requests[2].key }

      original.call(*args, **options)
    end
    answers = pay(*requests)
    expect(answers.values_at(0, 1, 3, 4)).to all(paid)
    expect(answers[2]).to eq(:alone)
    expect(orders.map { payments_of(it) }).to eq([1, 1, 0, 1, 1])
  end

  it "writes nothing for anybody when the transaction does not commit" do
    requests = Array.new(3) { request(new_order(merchant, 100)) }
    allow(db).to receive(:transaction).and_wrap_original do |original, *args, **options, &block|
      original.call(*args, **options) { block.call.tap { raise Sequel::DatabaseDisconnectError, "gone before commit" } }
    end
    expect { pay(*requests) }.to raise_error(Sequel::DatabaseDisconnectError)
    RSpec::Mocks.space.proxy_for(db).reset
    expect(requests.map { [payments_of(it.order_id), keys(it.key)] }).to all(eq([0, []]))
    expect(balance_of(wallet)).to eq(10_000)
  end

  it "pays once when groups and single payments race for the same orders, keys and wallet" do
    orders = Array.new(12) { new_order(merchant, 1_000) }
    requests = orders.map { request(it) }
    results = race(9) do |i|
      if i < 3 then pay(*requests.shuffle)
      elsif i < 6 then pay(*orders.shuffle.map { request(it) })
      else requests.rotate(i).map { |it| alone(it) rescue $! } # rubocop:disable Style
      end
    end
    expect(results).to all(be_an(Array))
    expect(balance_of(wallet)).to eq(0)
    expect(orders.map { payments_of(it) }.sort).to eq(([0] * 2) + ([1] * 10))
    # Everyone who used one key heard the same.
    heard = results.values_at(0, 1, 2).flatten.grep(paid).map { it.result["payment_id"] }
    expect(heard.uniq.size).to eq(heard.size)
  end

  it "shares transactions when many pay at once" do
    sizes = Queue.new
    observer = Module.new { extend Jwallet::Shared::GroupCommit::Silent }
    observer.define_singleton_method(:group) { |size:, **| sizes << size }
    observer.define_singleton_method(:split) { |*, **| nil }
    Jwallet::Shared::GroupCommit.observer = observer
    orders = Array.new(40) { new_order(merchant, 10) }
    sizes.clear
    results = race(40) do |i|
      Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: orders[i], wallet_id: wallet)
    end
    expect(results).to all(include("payment_id"))
    expect(sizes.size).to be < 40
    expect(balance_of(wallet)).to eq(9_600)
  ensure
    Jwallet::Shared::GroupCommit.observer = nil
  end
end
