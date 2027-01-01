# frozen_string_literal: true

RSpec.describe Features::Snapshot do
  def with(percentage: 0, stopped: false, shops: {})
    described_class.parse(stamp: nil, switches: JSON.generate([["deals", stopped, percentage, 3]]),
                          shops: JSON.generate(shops.map { |id, on| ["deals", id, on] }))
  end

  let(:shops) { Array.new(5_000) { SecureRandom.uuid } }

  def having(...) = shops.select { with(...).on?("deals", it) }

  it "says what the catalogue says when nobody touched anything" do
    untouched = described_class.parse(stamp: nil, switches: nil, shops: nil)
    Features::Catalog::ALL.each { |feature| expect(untouched.on?(feature.key, shops.first)).to be(feature.percentage == 100) }
  end

  it "gives a feature to about as many shops as it says" do
    expect(having(percentage: 0)).to be_empty
    expect(having(percentage: 10).size).to be_within(100).of(500)
    expect(having(percentage: 100)).to eq(shops)
  end

  it "only ever adds shops as the percentage goes up" do
    steps = [1, 5, 20, 50, 99, 100].map { |percentage| having(percentage:) }
    steps.each_cons(2) { |fewer, more| expect(fewer - more).to be_empty }
  end

  it "starts each feature with other shops" do
    places = shops.map { [described_class.place("deals", it), described_class.place("invoices", it)] }
    expect(places.count { |deals, invoices| deals < 10 && invoices < 10 }).to be_within(35).of(50)
  end

  it "lets a decision about one shop win over the percentage, and a stop over everything" do
    shop = shops.first
    expect(with(percentage: 0, shops: { shop => true })).to be_on("deals", shop.upcase)
    expect(with(percentage: 100, shops: { shop => false })).not_to be_on("deals", shop)
    expect(with(percentage: 100, shops: { shop => false })).to be_on("deals", shops.last)
    expect(with(percentage: 100, stopped: true, shops: { shop => true })).not_to be_on("deals", shop)
  end

  it "knows when nobody at all has it" do
    expect(with(percentage: 0)).not_to be_any("deals")
    expect(with(percentage: 0, shops: { shops.first => false })).not_to be_any("deals")
    expect(with(percentage: 0, shops: { shops.first => true })).to be_any("deals")
    expect(with(percentage: 50, stopped: true)).not_to be_any("deals")
  end

  it "notices what was turned on, and not what was turned off" do
    shop = shops.first
    more = [[{ stopped: true }, {}], [{ percentage: 10 }, { percentage: 11 }], [{}, { shops: { shop => true } }],
            [{ shops: { shop => false } }, {}]]
    more.each do |before, now|
      expect(with(**now).turned_on_since(with(**before))).to eq(["deals"]), "#{before} to #{now}"
      expect(with(**before).turned_on_since(with(**now))).to be_empty, "#{now} to #{before}"
    end
  end
end
