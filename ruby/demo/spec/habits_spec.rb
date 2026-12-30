# frozen_string_literal: true

RSpec.describe Jwallet::Demo::Habits do
  let(:crowd) { Jwallet::Demo::Catalog.crowd }
  let(:shop) { Jwallet::Demo::Catalog.shop("fern-and-field") }

  def away_for(buyer) = (0..180).select { |day| day > buyer.joins && !described_class.around?(buyer, day) }

  it "has some people stop coming and some return after a while" do
    early = crowd.select { |buyer| buyer.joins <= 60 }
    long_gone = early.reject { |buyer| (130..180).any? { described_class.around?(buyer, it) } }
    back = early.select { |buyer| away_for(buyer).size.between?(45, 90) && described_class.around?(buyer, 175) }
    expect(long_gone.size).to be_between(early.size * 0.2, early.size * 0.6) # those who only tried it once among them
    expect(back.size).to be_between(early.size * 0.06, early.size * 0.3)
  end

  it "leaves most of the crowd around on any day" do
    expect(described_class.around(crowd, shop, 180).size).to be > crowd.size / 2
  end

  it "only shapes the shop the visitor opens" do
    expect(described_class.around(crowd, Jwallet::Demo::Catalog.shop("northside-books"), 120)).to eq(crowd)
  end
end
