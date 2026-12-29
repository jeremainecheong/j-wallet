# frozen_string_literal: true

RSpec.describe Locations, :db do
  let(:merchant) { new_merchant }

  def save(name, **) = described_class.save(db, merchant_id: merchant, name:, **)
  def names(**) = described_class.list(db, merchant_id: merchant, **).map { it[:name] }

  it "opens, changes and closes places, within one shop" do
    canal = save(" Canal\u202E  Street ", address: "12 Canal Street")
    expect(canal).to include(name: "Canal Street", address: "12 Canal Street")
    save("Mill Lane")
    expect(save("Canal St", id: canal[:id])).to include(id: canal[:id], name: "Canal St", address: "")
    described_class.close(db, merchant_id: merchant, id: canal[:id])
    expect([names, names(closed: true)]).to eq([["Mill Lane"], ["Canal St", "Mill Lane"]])
    expect { described_class.find!(db, merchant_id: merchant, id: canal[:id]) }.to raise_error(described_class::NotFound)
  end

  it "reports another shop's place as missing" do
    theirs = described_class.save(db, merchant_id: new_merchant, name: "Theirs")
    [-> { described_class.find!(db, merchant_id: merchant, id: theirs[:id]) }, -> { save("Mine", id: theirs[:id]) },
     -> { described_class.close(db, merchant_id: merchant, id: theirs[:id]) },
     -> { described_class.find!(db, merchant_id: merchant, id: "x") }].each do |attempt|
      expect(&attempt).to raise_error(described_class::NotFound)
    end
  end

  it "keeps names apart while both are open" do
    first = save("Harbour")
    expect { save("harbour") }.to raise_error(described_class::InvalidRequest, /already have/)
    described_class.close(db, merchant_id: merchant, id: first[:id])
    expect(save("Harbour")[:id]).not_to eq(first[:id])
  end

  it "refuses names and addresses that make no sense" do
    [["", ""], ["x" * 61, ""], ["Fine", "x" * 201]].each do |name, address|
      expect { save(name, address:) }.to raise_error(described_class::InvalidRequest)
    end
  end

  it "says where an order was taken" do
    place = save("Harbour")
    order = Jwallet::Shared::Db.transaction(db) do
      Orders.create_within(db, merchant_id: merchant, intent: "CAPTURE", amount: usd(500), location_id: place[:id])
    end
    expect(Orders.to_h(order)).to include("location_id" => place[:id])
    expect(Orders.to_h(Orders.find!(db, new_order(merchant, 500)))).to include("location_id" => nil)
  end
end
