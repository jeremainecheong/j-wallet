# frozen_string_literal: true

RSpec.describe Jwallet::Demo::Prepaying do
  let(:shop) { Jwallet::Demo::Catalog.shop("fern-and-field") }
  let(:actions) { Jwallet::Demo::Actions.allocate }

  before do
    allow(actions).to receive_messages(prepaid: [{ id: "a", balance: 300 }, { id: "b", balance: 200 }], id_of: "me", db: nil)
    allow(Jwallet::Shared::Db).to receive(:transaction).and_yield
    allow(Prepaid).to receive(:put_own!).and_return({ amount: 550, prepaid_amount: 500 })
  end

  def use(amount) = actions.send(:use_prepaid, shop, :buyer, "order", amount)

  it "spends what they have and leaves the rest to pay" do
    expect(use(550)).to eq(50)
    expect(Prepaid).to have_received(:put_own!).with(nil, order_id: "order", credit_ids: %w[a b], buyer_id: "me")
  end

  it "keeps it for next time when a card could not take the rest" do
    expect(use(549)).to eq(549)
    expect(use(501)).to eq(501)
    expect(Prepaid).not_to have_received(:put_own!)
  end
end
