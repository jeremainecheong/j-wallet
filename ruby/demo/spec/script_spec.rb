# frozen_string_literal: true

RSpec.describe Jwallet::Demo::Script do
  let(:ends_at) { Time.utc(2026, 12, 29, 4, 30) }

  def script(**) = described_class.new(ends_at:, scale: 0.6, **)

  it "tells the same story every time" do
    expect(script.events(120)).to eq(described_class.new(ends_at:, scale: 0.6).events(120))
  end

  it "never runs past the moment the visitor arrives" do
    times = [179, 180].flat_map { |day| script.events(day).map(&:at) }
    expect(times).to all(be < ends_at)
  end

  it "has people out in the last hour, however early the demo starts" do
    early = described_class.new(ends_at: Time.utc(2026, 12, 29, 0, 20), scale: 0.1)
    recent = early.events(180).select { |event| event.at.to_i > early.ends_at - 3700 }
    expect(recent.size).to be >= 5
  end

  it "keeps shops busy during the audience's day" do
    singapore = script(utc_offset: 8 * 3600)
    hours = (100..110).flat_map { |day| singapore.events(day) }.grep(described_class::Purchase)
            .map { |e| (e.at.utc.hour + 8) % 24 }
    expect(hours).to all(be_between(6, 23))
  end

  it "brings in the whole cast, even in a short story" do
    short = described_class.new(ends_at:, days: 10)
    days = (0..10)
    expect(days.sum { |day| short.shops_opening(day).size }).to eq(Jwallet::Demo::Catalog::SHOPS.size)
    expect(days.sum { |day| short.buyers_joining(day).size }).to eq(Jwallet::Demo::Catalog.buyers.size)
  end

  it "has a few people at every shop who are always there, and many who came once" do
    bought = (0..180).flat_map { |day| script.events(day) }.grep(described_class::Purchase).reject(&:link)
    visits = bought.select { it.shop.slug == "northside-books" }.map { it.buyer.slug }.tally.values.sort
    expect(visits.last(5).sum).to be_between(visits.sum * 0.2, visits.sum * 0.55)
    expect(visits.count { it <= 2 }).to be > visits.size / 3
  end

  it "sells from every payment link, mostly to people without an account" do
    sales = (0..180).flat_map { |day| script.events(day) }.select { |e| e.is_a?(described_class::Purchase) && e.link }
    expect(sales.map(&:link).uniq).to match_array(Jwallet::Demo::Catalog::LINKS)
    expect(sales.count { |sale| sale.buyer.guest? }).to be_between(sales.size * 0.5, sales.size * 0.7)
  end

  it "keeps the till busy once it opens, today included" do
    opened = Jwallet::Demo::Catalog::TILL.opens
    sales = (0..180).to_h { |day| [day, script.events(day).grep(described_class::CounterSale)] }
    expect(sales.select { |_, sold| sold.any? }.keys.min).to be > opened
    expect(sales[180].size).to be >= 4
    expect(sales.values.flatten.map(&:amount)).to all(be_positive)
    expect(sales.values.flatten.map(&:tip)).to include(0).and include(be_positive)
  end

  it "takes orders ahead once the store opens, with a few still being made at the end" do
    opened = Jwallet::Demo::Takeaway::OPENS
    orders = (0..180).to_h { |day| [day, script.events(day).grep(described_class::OrderAhead)] }
    expect(orders.select { |_, placed| placed.any? }.keys.min).to be > opened
    expect(orders[180].count { |order| order.at > ends_at - 800 }).to be >= 5
    expect(orders.values.flatten.filter_map(&:twist).uniq).to contain_exactly("refunded", "cancelled")
  end

  it "has every counter sale rung up by someone at work at that till" do
    [130, 160, 180].each do |day|
      shifts = script.shifts(day)
      script.events(day).grep(described_class::CounterSale).each do |sale|
        expect(shifts.select { it.cover?(sale.at) }.map(&:stand)).to include(sale.stand)
      end
    end
    expect(script.shifts(180).map { |shift| shift.place.name }.uniq).to eq(["Mill Street", "Canal Row"])
  end

  it "gives nobody two shifts at once, and has someone at each till when the visitor arrives" do
    (0..23).each do |hour|
      story = described_class.new(ends_at: Time.utc(2026, 12, 29, hour, 30))
      story.shifts(180).group_by(&:seller).each_value do |shifts|
        shifts.sort_by(&:from).each_cons(2) { |one, two| expect(one.to).to be < two.from }
      end
      expect(story.shifts(180).select { it.to.nil? }.map(&:till)).to contain_exactly("Front counter", "Garden window", "Counter")
    end
  end

  it "sells out one of the visitor's limited links and leaves some of the other" do
    sold = (0..180).flat_map { |day| script.events(day) }.grep(described_class::Purchase).filter_map(&:link).map(&:slug).tally
    expect(sold["harvest-box"]).to be > 15
    expect(sold["wreath-class"]).to be_between(3, 11)
  end

  it "only uses addresses that can never belong to anyone" do
    addresses = Jwallet::Demo::Catalog::SHOPS.map(&:email) + Jwallet::Demo::Catalog.buyers.map(&:email)
    expect(addresses).to all(end_with(".example"))
    expect(addresses.uniq).to eq(addresses)
  end
end
