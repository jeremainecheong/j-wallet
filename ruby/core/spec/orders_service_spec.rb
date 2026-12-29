# frozen_string_literal: true

require "English"
require "jwallet/core/orders_service"
require "jwallet/core/merchants_service"
require "jwallet/core/wallet_service"
require "jwallet/core/onboarding_service"

RSpec.describe Jwallet::Core::OrdersService, :db do
  def v1 = Jwallet::Core::V1
  def idem = v1::IdempotencyContext.new(actor: "spec", key: SecureRandom.uuid)
  def money(amount) = v1::Money.new(amount_minor: amount, currency: "USD")

  subject(:orders) { described_class.new(db:) }

  let(:merchants) { Jwallet::Core::MerchantsService.new(db:) }

  it "creates a merchant and an order, pays it from a wallet and reports it COMPLETED" do
    merchant_id = merchants.create_merchant(v1::CreateMerchantRequest.new(idempotency: idem, name: "Shop", fee_bps: 250),
                                            nil).merchant_id
    onboarding = Jwallet::Core::OnboardingService.new(db:, allow_test_onboarding: true)
    onboarding.verify_for_test(v1::VerifyForTestRequest.new(idempotency: idem, merchant_id:), nil)
    created = orders.create_order(v1::CreateOrderRequest.new(idempotency: idem, merchant_id:, intent: :ORDER_INTENT_CAPTURE,
                                                             amount: money(2_000), merchant_reference: "inv-7"), nil).order
    expect(created.status).to eq(:ORDER_STATUS_CREATED)

    paid = orders.pay_with_wallet(
      v1::PayWithWalletRequest.new(idempotency: idem, order_id: created.id, wallet_id: new_wallet(balance: 5_000)), nil
    )

    expect(paid.fee).to eq(money(50))
    expect(paid.order).to have_attributes(status: :ORDER_STATUS_COMPLETED, payment_id: paid.payment_id)
    expect(orders.get_order(v1::GetOrderRequest.new(id: created.id), nil).order)
      .to have_attributes(merchant_reference: "inv-7", payment_id: paid.payment_id, merchant_name: "Shop")
    expect(orders.list_orders(v1::ListOrdersRequest.new(merchant_id:), nil).orders.first.payment_id).to eq(paid.payment_id)
    expect(created.payment_id).to eq("")
  end

  it "says how much of each order went back, and keeps its status" do
    merchant_id = new_merchant
    order_ids = Array.new(3) { new_order(merchant_id, 2_000) }
    wallet_id = new_wallet(balance: 10_000)
    payments = order_ids.map { Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: it, wallet_id:) }
    refund = lambda do |payment, minor|
      Refunds.create(db, actor: "spec", key: SecureRandom.uuid, payment_id: payment["payment_id"], amount: usd(minor))
    end
    refund.call(payments[0], 500)
    refund.call(payments[0], 250)
    refund.call(payments[1], 2_000)
    # A card refund that failed gave nothing back.
    failed = refund.call(payments[2], 100)
    db[Refunds::TABLE].where(id: failed["id"]).update(status: "FAILED")

    listed = orders.list_orders(v1::ListOrdersRequest.new(merchant_id:), nil).orders.to_h { [it.id, it] }
    expect(listed.values_at(*order_ids).map(&:refunded_minor)).to eq([750, 2_000, 0])
    expect(listed.values.map(&:status).uniq).to eq([:ORDER_STATUS_COMPLETED])
    expect(orders.get_order(v1::GetOrderRequest.new(id: order_ids[0]), nil).order)
      .to have_attributes(refunded_minor: 750, payment_id: payments[0]["payment_id"])
  end

  it "maps a second payment of the same order to FAILED_PRECONDITION" do
    order_id = new_order(new_merchant, 100)
    pay = lambda {
      orders.pay_with_wallet(v1::PayWithWalletRequest.new(idempotency: idem, order_id:, wallet_id: new_wallet(balance: 500)), nil)
    }
    pay.call
    expect { pay.call }.to raise_error(GRPC::FailedPrecondition, /COMPLETED/)
  end

  it "requires an intent, and refuses to capture an order with no authorized card payment" do
    request = v1::CreateOrderRequest.new(idempotency: idem, merchant_id: new_merchant, amount: money(100))
    expect { orders.create_order(request, nil) }.to raise_error(GRPC::InvalidArgument, /intent/)
    capture = v1::CaptureOrderRequest.new(idempotency: idem, order_id: new_order(new_merchant, 100, intent: "AUTHORIZE"))
    expect { orders.capture_order(capture, nil) }.to raise_error(GRPC::FailedPrecondition, /no authorized/)
  end

  it "lists orders with created_at and has_more" do
    merchant_id = new_merchant
    2.times { new_order(merchant_id, 100) }
    page = orders.list_orders(v1::ListOrdersRequest.new(merchant_id:, limit: 1), nil)
    expect(page.has_more).to be(true)
    expect(page.orders.first.created_at.seconds).to be_within(60).of(Time.now.to_i)
  end

  it "returns the same created_at on an idempotent replay" do
    request = v1::CreateOrderRequest.new(idempotency: v1::IdempotencyContext.new(actor: "spec", key: SecureRandom.uuid),
                                         merchant_id: new_merchant, intent: :ORDER_INTENT_CAPTURE,
                                         amount: v1::Money.new(amount_minor: 100, currency: "USD"))
    first = orders.create_order(request, nil)
    expect(orders.create_order(request, nil)).to eq(first)
  end

  it "attaches a machine-readable error code" do
    error = orders.get_order(v1::GetOrderRequest.new(id: SecureRandom.uuid), nil) rescue $ERROR_INFO # rubocop:disable Style/RescueModifier
    expect(error).to be_a(GRPC::NotFound)
    expect(error.metadata).to eq("error-code" => "resource_missing")
  end
end
