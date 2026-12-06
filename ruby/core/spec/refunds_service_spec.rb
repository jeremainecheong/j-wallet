# frozen_string_literal: true

require "jwallet/core/refunds_service"

RSpec.describe Jwallet::Core::RefundsService, :db do
  def v1 = Jwallet::Core::V1
  def idem = v1::IdempotencyContext.new(actor: "spec", key: SecureRandom.uuid)
  def money(amount) = v1::Money.new(amount_minor: amount, currency: "USD")

  subject(:refunds) { described_class.new(db:) }

  let(:payment_id) do
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: new_order(new_merchant, 8_000),
                                 wallet_id: new_wallet(balance: 8_000)).fetch("payment_id")
  end

  def create(amount = nil)
    request = v1::CreateRefundRequest.new(idempotency: idem, payment_id:, amount: amount && money(amount))
    refunds.create_refund(request, nil).refund
  end

  it "refunds part of a payment, then the rest, and lists both with nothing remaining" do
    first = create(5_000)
    expect(first.status).to eq(:REFUND_STATUS_SUCCEEDED)
    expect(first).to have_attributes(payment_type: "WALLET", merchant_id: Payments.find!(db, payment_id)[:merchant_id],
                                     stripe_payment_intent_id: "")
    expect(refunds.get_refund(v1::GetRefundRequest.new(id: first.id), nil).refund).to eq(first)
    expect(create.amount).to eq(money(3_000))

    listed = refunds.list_refunds(v1::ListRefundsRequest.new(payment_id:), nil)
    expect(listed.refunds.map { |refund| refund.amount.amount_minor }).to eq([5_000, 3_000])
    expect(listed.remaining).to eq(money(0))
  end

  it "refunds and lists by order, returning every refund it created" do
    order_id = Payments.find!(db, payment_id)[:order_id]
    request = v1::CreateRefundRequest.new(idempotency: idem, order_id:, amount: money(3_000))
    created = refunds.create_refund(request, nil)

    expect(created.refunds.map(&:id)).to eq([created.refund.id])
    expect(created.refund).to have_attributes(payment_id:, amount: money(3_000))
    listed = refunds.list_refunds(v1::ListRefundsRequest.new(order_id:), nil)
    expect(listed.refunds.map(&:id)).to eq([created.refund.id])
    expect(listed.remaining).to eq(money(5_000))
  end

  it "refuses refunds while the payment is disputed or after it was charged back, not after a win" do
    dispute_id = db[Sequel[:cases][:disputes]].insert(
      stripe_dispute_id: "dp_#{SecureRandom.hex(6)}", stripe_charge_id: "ch_1", payment_id:, amount: 8_000,
      currency: "USD", reason: "fraudulent", status: "NEEDS_RESPONSE"
    )
    order_id = Payments.find!(db, payment_id)[:order_id]
    by_order = v1::CreateRefundRequest.new(idempotency: idem, order_id:)

    expect { create(1_000) }.to raise_error(GRPC::FailedPrecondition, /under dispute/) { |e|
      expect(e.metadata["error-code"]).to eq("payment_disputed")
    }
    expect { refunds.create_refund(by_order, nil) }.to raise_error(GRPC::FailedPrecondition, /under dispute/)
    db[Sequel[:cases][:disputes]].where(id: dispute_id).update(status: "LOST")
    expect { create(1_000) }.to raise_error(GRPC::FailedPrecondition, /charged back/)
    db[Sequel[:cases][:disputes]].where(id: dispute_id).update(status: "WON")
    expect(create(1_000).status).to eq(:REFUND_STATUS_SUCCEEDED)
  end

  it "maps business rejections to gRPC status codes" do
    create(5_000)
    expect { create(5_000) }.to raise_error(GRPC::FailedPrecondition, /exceeds/)
    expect { create(0) }.to raise_error(GRPC::InvalidArgument, /positive/)
    expect { refunds.get_refund(v1::GetRefundRequest.new(id: SecureRandom.uuid), nil) }.to raise_error(GRPC::NotFound)
    expect { refunds.list_refunds(v1::ListRefundsRequest.new(payment_id: SecureRandom.uuid), nil) }.to raise_error(GRPC::NotFound)
    expect do
      refunds.complete_card_refund(v1::CompleteCardRefundRequest.new(refund_id: SecureRandom.uuid, stripe_refund_id: "re_1"), nil)
    end.to raise_error(GRPC::NotFound)
  end
end
