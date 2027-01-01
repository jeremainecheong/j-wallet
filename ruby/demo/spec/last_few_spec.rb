# frozen_string_literal: true

RSpec.describe Jwallet::Demo::Live do
  let(:box) { Jwallet::Demo::Catalog::LINKS.find { it.slug == "harvest-box" } }
  let(:world) { instance_double(Jwallet::Demo::World, links: { box.slug => {} }, link: { "code" => "b0x" }, buyer: { "buyer_id" => "b1" }) }
  let(:row) { { id: "l1", merchant_id: "m1", quantity: 15, taken: 15 } }
  let(:actions) { Jwallet::Demo::Actions.new(db: nil, admin: nil, stripe: nil, world:) }

  before do
    allow(PaymentLinks).to receive(:find_by_code!).with(nil, "b0x") { row }
    allow(PaymentLinks).to receive(:update)
  end

  it "puts the last few back on sale, so that a visitor always finds some" do
    actions.keep_on_sale(box, described_class::LAST_FEW)
    expect(PaymentLinks).to have_received(:update).with(nil, merchant_id: "m1", id: "l1", quantity: 18)
  end

  it "adds nothing while there are enough, or where there is no limit" do
    [row.merge(taken: 12), row.merge(quantity: nil, taken: 0)].each do |enough|
      row.replace(enough)
      actions.keep_on_sale(box, described_class::LAST_FEW)
    end
    expect(PaymentLinks).not_to have_received(:update)
  end

  it "lets the crowd buy until only those are left" do
    live = described_class.new(actions:, backdate: nil)
    shop = Jwallet::Demo::Catalog.shop(box.shop)
    bought = -> { Array.new(200) { live.send(:link_purchase, shop) }.compact }
    row[:taken] = 12
    expect(bought.call).to be_empty
    row[:taken] = 11
    expect(bought.call).to all(have_attributes(link: box))
    expect(bought.call).not_to be_empty
  end
end
