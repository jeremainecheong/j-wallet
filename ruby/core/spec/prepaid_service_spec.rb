# frozen_string_literal: true

require "jwallet/core/server"

RSpec.describe Jwallet::Core::PrepaidService, :db do
  let(:service) { described_class.new(db:) }
  let(:v1) { Jwallet::Core::V1 }
  let!(:merchant) { new_merchant }
  let!(:buyer) { SecureRandom.uuid }
  let!(:wallet) { new_wallet(balance: 10_000, owner_id: buyer) }

  def idempotency = v1::IdempotencyContext.new(actor: "spec", key: SecureRandom.uuid)
  def list(**) = service.list_credits(v1::ListCreditsRequest.new(buyer_id: buyer, **), nil).credits

  def put(order_id, ids, by: buyer)
    service.put_prepaid(v1::PutPrepaidRequest.new(order_id:, buyer_id: by, credit_ids: ids), nil).order
  end

  def pay(order_id, expected)
    service.pay_with_prepaid(v1::PayWithPrepaidRequest.new(idempotency:, order_id:, expected_minor: expected, buyer_id: buyer),
                             nil)
  end

  def sell
    order, = Jwallet::Shared::Db.transaction(db) do
      Prepaid.sell!(db, merchant_id: merchant, kind: "DEAL", paid: usd(5_000), value: 5_500, owner_id: buyer,
                        name: "$55 to spend")
    end
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: order[:id], wallet_id: wallet)
  end

  it "lists what a buyer holds, puts it on an order and pays with it" do
    expect(list).to be_empty
    sell
    credit = list.first
    expect(credit).to have_attributes(merchant_name: "Spec Shop", kind: "DEAL", value_minor: 5_500, balance_minor: 5_500,
                                      status: "ACTIVE")
    order_id = new_order(merchant, 2_000)
    expect(put(order_id, [credit.id])).to have_attributes(prepaid_minor: 2_000)

    paid = pay(order_id, 2_000)
    expect(paid.order).to have_attributes(status: :ORDER_STATUS_COMPLETED, payment_id: paid.payment_id)
    expect(db[Payments::TABLE].where(id: paid.payment_id).get(:buyer_id)).to eq(buyer)
    expect(list(merchant_id: merchant, currency: "USD").map(&:balance_minor)).to eq([3_500])
  end

  it "hides other people's credits and says when one is gone" do
    sell
    id = list.first.id
    first, second = Array.new(2) { new_order(merchant, 5_500) }
    expect { put(first, [id], by: SecureRandom.uuid) }.to raise_error(GRPC::NotFound)
    expect { put(first, [id], by: "") }.to raise_error(GRPC::NotFound)
    [first, second].each { put(it, [id]) }
    pay(first, 5_500)
    expect { pay(second, 5_500) }.to raise_error(GRPC::FailedPrecondition) { expect(it.metadata["error-code"]).to eq("prepaid_gone") }
    expect(put(second, []).prepaid_minor).to eq(0)
  end
end
