# frozen_string_literal: true

require "jwallet/core/funds_service"

RSpec.describe Jwallet::Core::FundsService, :db do
  subject(:funds) { described_class.new(db:) }

  def v1 = Jwallet::Core::V1
  def idem = v1::IdempotencyContext.new(actor: "spec", key: SecureRandom.uuid)
  def money(amount) = v1::Money.new(amount_minor: amount, currency: "USD")

  let(:merchant) { new_merchant }

  def balances = funds.get_merchant_balances(v1::GetMerchantBalancesRequest.new(merchant_id: merchant, currency: "USD"), nil)

  it "places, lists and releases a hold and reports balances by bucket" do
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: new_order(merchant, 1_000),
                                 wallet_id: new_wallet(balance: 1_000))
    Funds.release_pending(db, merchant_id: merchant, currency: "USD", as_of: Time.now + 5)

    placed = funds.place_hold(v1::PlaceHoldRequest.new(idempotency: idem, merchant_id: merchant, amount: money(250),
                                                       reason: "review", kind: :HOLD_KIND_HOLD), nil)
    expect(balances).to have_attributes(available: money(750), held: money(250), total: money(1_000))

    listed = funds.list_holds(v1::ListHoldsRequest.new(merchant_id: merchant, status: :HOLD_STATUS_ACTIVE), nil).holds
    expect(listed.map(&:id)).to eq([placed.hold_id])
    expect(listed.first).to have_attributes(kind: :HOLD_KIND_HOLD, amount: money(250), reason: "review")

    funds.release_hold(v1::ReleaseHoldRequest.new(idempotency: idem, hold_id: placed.hold_id), nil)
    expect(balances).to have_attributes(available: money(1_000), held: money(0))
  end

  it "maps errors to status codes" do
    expect { funds.place_hold(v1::PlaceHoldRequest.new(idempotency: idem, merchant_id: merchant, amount: money(1)), nil) }
      .to raise_error(GRPC::InvalidArgument, /kind/)
    expect { funds.release_hold(v1::ReleaseHoldRequest.new(idempotency: idem, hold_id: SecureRandom.uuid), nil) }
      .to raise_error(GRPC::NotFound)
    request = v1::SetReservePolicyRequest.new(idempotency: idem, merchant_id: merchant, reserve_bps: 20_000, reserve_days: 1)
    expect { funds.set_reserve_policy(request, nil) }.to raise_error(GRPC::InvalidArgument, /reserve_bps/)
  end
end
