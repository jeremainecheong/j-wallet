# frozen_string_literal: true

require "jwallet/core/store_service"

RSpec.describe Jwallet::Core::StoreService, :db do
  subject(:service) { described_class.new(db:) }

  let(:merchant_id) { new_merchant }
  let(:slug) { "shop-#{SecureRandom.hex(4)}" }
  let!(:bun) do
    served = { name: "Served", kind: "ONE", choices: [{ name: "Cold", price: 0 }, { name: "Warm", price: 50 }] }
    Catalog.save(db, merchant_id:, name: "Bun", price: 350, online: true, count: { count: 5 }, options: [served])
  end
  let(:warm) { bun[:options].first["choices"].last["id"] }
  let(:wallet) { new_wallet(balance: 20_00) }

  before do
    ranges = Store::Calendar::DAYS.map { v1::OpeningHours.new(day: it, opens: 0, closes: 1440) }
    call(:save_store, v1::SaveStoreRequest.new(merchant_id:, slug:, hours: v1::StoreHours.new(ranges:), address: "1 Elm St",
                                               time_zone: "Asia/Singapore", published: true))
  end

  def v1 = Jwallet::Core::V1
  def call(rpc, request) = service.public_send(rpc, request, nil)
  def once = v1::IdempotencyContext.new(actor: "spec", key: SecureRandom.uuid)
  def stock = db[Catalog::PRODUCTS].where(id: bun[:id]).get(:stock)
  def refusal(code) = raise_error(GRPC::FailedPrecondition) { expect(it.metadata["error-code"]).to eq(code) }

  def place
    lines = [v1::TillSaleLine.new(item_id: bun[:id], choices: [warm], quantity: 2)]
    call(:place_store_order, v1::PlaceStoreOrderRequest.new(idempotency: once, slug:, lines:, subtotal_minor: 800,
                                                            customer: "Ines", follow_url: "http://x/o/"))
  end

  def paid
    place.tap { Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: it.order_id, wallet_id: wallet) }
  end

  it "shows the store with what it sells and when" do
    front = call(:resolve_store, v1::ResolveStoreRequest.new(slug: slug.upcase))
    expect(front).to have_attributes(address: "1 Elm St", opens_at: nil, closes_at: be_a(Google::Protobuf::Timestamp),
                                     items: [have_attributes(name: "Bun", stock: 5)])
    expect(front.store).to have_attributes(merchant_name: "Spec Shop", time_zone: "Asia/Singapore", published: true)
    expect(front.days.map { it.times.size }).to all(be_positive)
    expect { call(:resolve_store, v1::ResolveStoreRequest.new(slug: "nowhere")) }.to raise_error(GRPC::NotFound)
    expect(call(:get_store, v1::GetStoreRequest.new(merchant_id: new_merchant)).merchant_id).to eq("")
  end

  it "keeps the shop's clock and limits" do
    save = ->(**fields) { call(:save_store, v1::SaveStoreRequest.new(merchant_id:, **fields)) }
    expect(save[slot_limit: 4].slot_limit).to eq(4)
    expect(save[slot_limit: 0].has_slot_limit?).to be(false)
    expect { save[time_zone: "Mars/Base"] }.to raise_error(GRPC::InvalidArgument)
    expect(call(:pause_store, v1::PauseStoreRequest.new(merchant_id:, minutes: 15)).paused_until).to be_truthy
    expect(call(:set_store_prep, v1::SetStorePrepRequest.new(merchant_id:, minutes: 25)).prep_minutes).to eq(25)
  end

  it "follows an order from paying to collected" do
    order = place
    expect(order).to have_attributes(state: :STORE_ORDER_STATE_UNPAID, address: "1 Elm St", store_slug: slug,
                                     lines: [have_attributes(name: "Bun", detail: "Warm", quantity: 2)])
    expect { call(:cancel_store_order, v1::CancelStoreOrderRequest.new(idempotency: once, code: order.code)) }
      .to refusal("store_order_unpaid")
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: order.order_id, wallet_id: wallet)
    queued = call(:list_store_queue, v1::ListStoreQueueRequest.new(merchant_id:)).orders.first
    expect(queued).to have_attributes(id: order.id, state: :STORE_ORDER_STATE_NEW, number: order.number)
    done = call(:move_store_order, v1::MoveStoreOrderRequest.new(merchant_id:, id: order.id, state: :STORE_ORDER_STATE_COLLECTED))
    expect(done.state).to eq(:STORE_ORDER_STATE_COLLECTED)
    expect(call(:list_closed_store_orders, v1::ListClosedStoreOrdersRequest.new(merchant_id:)).orders.first.id).to eq(order.id)
  end

  it "gives everything back when the customer cancels, once" do
    order = paid
    expect([stock, balance_of(wallet)]).to eq([3, 12_00])
    cancel = v1::CancelStoreOrderRequest.new(idempotency: once, code: order.code)
    2.times do
      answer = call(:cancel_store_order, cancel)
      expect(answer.order).to have_attributes(state: :STORE_ORDER_STATE_CANCELLED, cancelled_by: "CUSTOMER")
      expect(answer.refunds.first).to have_attributes(status: :REFUND_STATUS_SUCCEEDED, amount: v1::Money.new(usd(8_00).to_h))
    end
    expect([stock, balance_of(wallet)]).to eq([5, 20_00])
    expect(call(:list_store_queue, v1::ListStoreQueueRequest.new(merchant_id:)).orders).to be_empty
  end

  it "shows what a discount code took off, and gives back only what was paid" do
    terms = { code: "SPRING25", kind: "PERCENT", currency: "USD", percent_bps: 2_500, min_spend: 0 }
    Discounts.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id:, terms:)
    order = place
    Discounts.apply(db, order_id: order.order_id, code: "spring25", buyer_id: nil)
    order = call(:resolve_store_order, v1::ResolveStoreOrderRequest.new(code: order.code))
    expect(order).to have_attributes(total: v1::Money.new(usd(6_00).to_h), discount: v1::Money.new(usd(2_00).to_h),
                                     discount_code: "SPRING25")
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: order.order_id, wallet_id: wallet)
    call(:cancel_store_order, v1::CancelStoreOrderRequest.new(idempotency: once, code: order.code))
    expect(balance_of(wallet)).to eq(20_00)
  end

  it "refunds what is left when the shop cancels" do
    order = paid
    Refunds.create_for_order(db, actor: "spec", key: SecureRandom.uuid, order_id: order.order_id, amount: usd(3_00))
    answer = call(:cancel_store_order, v1::CancelStoreOrderRequest.new(idempotency: once, merchant_id:, id: order.id))
    expect(answer.order).to have_attributes(cancelled_by: "SHOP", refunded: v1::Money.new(usd(8_00).to_h))
    expect(balance_of(wallet)).to eq(20_00)
    elsewhere = v1::CancelStoreOrderRequest.new(idempotency: once, merchant_id: new_merchant, id: order.id)
    expect { call(:cancel_store_order, elsewhere) }
      .to raise_error(GRPC::NotFound)
  end

  it "takes back what the order earned, and leaves disputed money alone" do
    terms = { kind: "CASHBACK", currency: "USD", percent_bps: 1_000, min_purchase: 0, expiry_months: 6 }
    Rewards.set_program(db, merchant_id:, actor: "spec", terms:)
    credit = -> { db[Rewards::MEMBERS].where(merchant_id:).sum(:credit) }
    order = paid
    expect(credit.call).to eq(80)
    cancel = v1::CancelStoreOrderRequest.new(idempotency: once, merchant_id:, id: order.id)
    allow(Disputes).to receive(:refund_blocker).and_return("the bank is looking into it", nil)
    expect { call(:cancel_store_order, cancel) }.to refusal("payment_disputed")
    expect([credit.call, stock, balance_of(wallet)]).to eq([80, 3, 12_00])
    call(:cancel_store_order, v1::CancelStoreOrderRequest.new(idempotency: once, merchant_id:, id: order.id))
    expect([credit.call, stock, balance_of(wallet)]).to eq([0, 5, 20_00])
    expect(Funds.balances(db, merchant_id, "USD")[:total]).to eq(0)
  end
end
