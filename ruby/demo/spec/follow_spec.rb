# frozen_string_literal: true

RSpec.describe Jwallet::Demo::Follow do
  let(:actions) { instance_double(Jwallet::Demo::Actions, order: "order-1", db: Sequel.mock, world:) }
  let(:world) { instance_double(Jwallet::Demo::World, shop: { "merchant_id" => "shop-1" }) }

  def follow(shared: true) = described_class.new(actions:, shared:)

  it "gives a visitor a few orders, then asks them to wait, and the next visitor their own" do
    sales = follow
    answers = Array.new(7) { sales.start(visitor: "a") }
    expect(answers.first(6)).to all(eq("order_id" => "order-1"))
    expect(answers.last).to be_between(1, 30)
    expect(sales.start(visitor: "b")).to include("order_id")
  end

  it "never counts at home" do
    sales = follow(shared: false)
    expect(Array.new(20) { sales.start(visitor: "a") }).to all(include("order_id"))
  end

  it "tells the payment the customer made, not the reward the shop paid" do
    allow(Orders).to receive(:find!).and_return({ merchant_id: "shop-1", status: "COMPLETED" })
    actions.db.fetch = [{ id: "reward", method: "REWARD" }, { id: "wallet", method: "WALLET" }]
    expect(follow.look("order-1")).to eq("paid" => true, "payment_id" => "wallet")
  end

  it "says nothing about other shops' orders" do
    allow(Orders).to receive(:find!).and_return({ merchant_id: "shop-2", status: "COMPLETED" })
    expect(follow.look("order-2")).to be_nil
    allow(Orders).to receive(:find!).and_raise(Orders::NotFound)
    expect(follow.look("nothing")).to be_nil
  end
end
