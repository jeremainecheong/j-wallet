# frozen_string_literal: true

require "jwallet/core/orders_service"
require "jwallet/core/refunds_service"
require "jwallet/core/rewards_service"

RSpec.describe Jwallet::Core::RewardsService, :db do
  def v1 = Jwallet::Core::V1
  def idem = v1::IdempotencyContext.new(actor: "spec", key: SecureRandom.uuid)

  subject(:rewards) { described_class.new(db:) }

  let(:orders) { Jwallet::Core::OrdersService.new(db:) }
  let(:merchant_id) { new_merchant }
  let(:buyer_id) { SecureRandom.uuid }
  let(:wallet_id) { new_wallet(balance: 50_000, owner_id: buyer_id) }
  let(:terms) { { kind: "CASHBACK", currency: "USD", percent_bps: 500, expiry_months: 6 } }

  def start(**changes)
    program = v1::RewardProgram.new(**terms, **changes)
    rewards.set_reward_program(v1::SetRewardProgramRequest.new(merchant_id:, actor: "user:1", program:), nil)
  end

  def pay(order_id, reward_minor: 0)
    orders.pay_with_wallet(v1::PayWithWalletRequest.new(idempotency: idem, order_id:, wallet_id:, reward_minor:), nil)
  end

  it "sets terms, pays with a reward and reports both sides" do
    expect(start).to have_attributes(kind: "CASHBACK", percent_bps: 500, every: 0)
    expect(pay(new_order(merchant_id, 10_000)).reward).to have_attributes(earned_minor: 500, credit_minor: 500)

    order_id = new_order(merchant_id, 800)
    offer = rewards.get_order_reward(v1::GetOrderRewardRequest.new(order_id:, buyer_id:), nil)
    expect(offer).to have_attributes(usable_minor: 500, reward: have_attributes(merchant_name: "Spec Shop", visits: 1))
    expect(pay(order_id, reward_minor: 500).reward).to have_attributes(used_minor: 500, credit_minor: 15)
    expect(orders.get_order(v1::GetOrderRequest.new(id: order_id), nil).order.reward.amount_minor).to eq(500)

    mine = rewards.list_buyer_rewards(v1::ListBuyerRewardsRequest.new(buyer_id:), nil).rewards
    expect(mine).to contain_exactly(have_attributes(merchant_id:, credit: v1::Money.new(amount_minor: 15, currency: "USD")))
    results = rewards.get_rewards(v1::GetRewardsRequest.new(merchant_id:), nil)
    expect(results).to have_attributes(visits: 2, cost: have_attributes(amount_minor: 500), returning_members: 1)
    expect(results.weeks.size).to eq(12)

    rewards.end_reward_program(v1::EndRewardProgramRequest.new(merchant_id:), nil)
    expect(rewards.get_rewards(v1::GetRewardsRequest.new(merchant_id:), nil).program).to be_nil
  end

  it "says when the reward shown is gone, and what is wrong with terms" do
    start
    expect { pay(new_order(merchant_id, 800), reward_minor: 100) }.to raise_error(GRPC::FailedPrecondition) { |error|
      expect(error.metadata).to include("error-code" => "reward_changed")
    }
    expect { start(percent_bps: 9000) }.to raise_error(GRPC::InvalidArgument, /percent_bps/)
    expect { rewards.set_reward_program(v1::SetRewardProgramRequest.new(merchant_id:, actor: "a"), nil) }
      .to raise_error(GRPC::InvalidArgument)
    expect { rewards.get_rewards(v1::GetRewardsRequest.new(merchant_id: SecureRandom.uuid), nil) }.to raise_error(GRPC::NotFound)
  end

  it "expires nothing that still has time" do
    start
    pay(new_order(merchant_id, 1_000))
    rewards.expire_rewards(v1::ExpireRewardsRequest.new, nil)
    expect(rewards.list_buyer_rewards(v1::ListBuyerRewardsRequest.new(buyer_id:),
                                      nil).rewards.first.credit.amount_minor).to eq(50)
  end

  it "says what a guest's gift card has left, on an order and at the till" do
    GiftCards.set_shop(db, merchant_id:, enabled: true)
    gift = GiftCards.buy(db, actor: "spec", key: SecureRandom.uuid, shop_code: GiftCards.shop(db, merchant_id)[:code],
                             amount: 5_000, from_name: "Theo", to_name: "Ana")
    pay(gift)
    code = GiftCards.sold!(db, gift)[:code]
    id = Till::Sales.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id:, subtotal: 300,
                                lines: [{ name: "Tea", price: 300, quantity: 1 }])
    sale = Till::Sales.find!(db, merchant_id:, id:)
    counter = { till_sale_code: sale[:code] }
    order = { order_id: new_order(merchant_id, 800) }
    left = ->(at) { rewards.get_order_reward(v1::GetOrderRewardRequest.new(**at), nil).prepaid&.amount_minor }
    at_till = Till::Sales.open_order(db, code: sale[:code], tip: 0, total: 300)[:id]
    { order => order[:order_id], counter => at_till }.each do |at, order_id|
      expect(left.call(at)).to be_nil
      GiftCards.use(db, order_id:, code:)
      expect(left.call(at)).to eq(5_000)
    end
  end
end
