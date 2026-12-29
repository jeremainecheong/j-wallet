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

  def use(order_id, use: true, by: buyer)
    service.use_prepaid(v1::UsePrepaidRequest.new(order_id:, buyer_id: by, use:), nil).order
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
    expect(use(order_id)).to have_attributes(prepaid_minor: 2_000)

    paid = pay(order_id, 2_000)
    expect(paid.order).to have_attributes(status: :ORDER_STATUS_COMPLETED, payment_id: paid.payment_id)
    expect(db[Payments::TABLE].where(id: paid.payment_id).get(:buyer_id)).to eq(buyer)
    expect(list(merchant_id: merchant, currency: "USD").map(&:balance_minor)).to eq([3_500])
  end

  it "leaves out other people's credits and says when one is gone" do
    sell
    first, second = Array.new(2) { new_order(merchant, 5_500) }
    expect([SecureRandom.uuid, ""].map { use(first, by: it).prepaid_minor }).to eq([0, 0])
    [first, second].each { use(it) }
    pay(first, 5_500)
    expect { pay(second, 5_500) }.to raise_error(GRPC::FailedPrecondition) { expect(it.metadata["error-code"]).to eq("prepaid_gone") }
    expect(use(second).prepaid_minor).to eq(0)
  end

  it "stays off when the buyer keeps it for later, and off what it cannot pay for" do
    sell
    order_id = new_order(merchant, 2_000)
    expect([true, false].map { use(order_id, use: it).prepaid_minor }).to eq([2_000, 0])
    for_later = Orders.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: merchant, intent: "AUTHORIZE",
                                  amount: usd(900))
    expect(use(for_later["id"]).prepaid_minor).to eq(0)
  end

  it "tells the checkout what the buyer has there" do
    rewards = Jwallet::Core::RewardsService.new(db:)
    order_id = new_order(merchant, 2_000)
    ask = ->(**who) { rewards.get_order_reward(v1::GetOrderRewardRequest.new(order_id:, **who), nil).prepaid&.amount_minor }
    expect(ask.call(buyer_id: buyer)).to be_nil
    sell
    expect([ask.call, ask.call(buyer_id: buyer)]).to eq([nil, 5_500])
  end

  it "shows in the buyer's activity, with what a refund puts back" do
    sell
    order_id = new_order(merchant, 6_000)
    use(order_id)
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id:, wallet_id: wallet)
    Refunds.create_for_order(db, actor: "spec", key: SecureRandom.uuid, order_id:, amount: nil)
    moves = Wallet.activity(db, wallet_id: wallet).entries.select { it.order_id == order_id }
    expect(moves.map { [it.kind, it.amount.amount_minor] })
      .to contain_exactly([:prepaid_refund, 5_500], [:refund, 500], [:prepaid_payment, -5_500], [:order_payment, -500])
    expect(moves.map(&:merchant_name).uniq).to eq(["Spec Shop"])
  end
end
