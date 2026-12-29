# frozen_string_literal: true

require "jwallet/core/server"

RSpec.describe Jwallet::Core::DiscountsService, :db do
  let(:service) { described_class.new(db:) }
  let(:merchant) { new_merchant }
  let(:v1) { Jwallet::Core::V1 }

  def create(**terms)
    asked = v1::Discount.new(code: "welcome10", kind: "PERCENT", currency: "USD", percent_bps: 1_000, **terms)
    idempotency = v1::IdempotencyContext.new(actor: "spec", key: SecureRandom.uuid)
    service.create_discount(v1::CreateDiscountRequest.new(idempotency:, merchant_id: merchant, discount: asked), nil)
  end

  it "makes, lists, uses and stops a code" do
    made = create(max_uses: 5, expires_at: Google::Protobuf::Timestamp.new(seconds: Time.now.to_i + 3_600))
    expect(made.to_h).to include(code: "WELCOME10", active: true, max_uses: 5)
    order_id = new_order(merchant, 2_000)
    applied = service.apply_discount(v1::ApplyDiscountRequest.new(order_id:, code: "WELCOME10"), nil).order
    expect(applied).to have_attributes(discount_code: "WELCOME10", discount_minor: 200, merchant_name: "Spec Shop")
    expect(applied.amount.amount_minor).to eq(1_800)
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id:, wallet_id: new_wallet(balance: 5_000))
    listed = service.list_discounts(v1::ListDiscountsRequest.new(merchant_id: merchant), nil).discounts.first
    expect([listed.uses, listed.sales.amount_minor, listed.given.amount_minor]).to eq([1, 1_800, 200])
    expect(service.stop_discount(v1::StopDiscountRequest.new(merchant_id: merchant, id: made.id), nil).active).to be(false)
  end

  it "says why a code is refused" do
    order_id = new_order(merchant, 2_000)
    expect { service.apply_discount(v1::ApplyDiscountRequest.new(order_id:, code: "NOPE"), nil) }
      .to raise_error(GRPC::FailedPrecondition) { expect(it.metadata["error-code"]).to eq("discount_unknown") }
    expect(service.remove_discount(v1::RemoveDiscountRequest.new(order_id:), nil).order.amount.amount_minor).to eq(2_000)
    expect { create(percent_bps: 0) }.to raise_error(GRPC::InvalidArgument)
  end
end
