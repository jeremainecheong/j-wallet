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

  it "only uses addresses that can never belong to anyone" do
    addresses = Jwallet::Demo::Catalog::SHOPS.map(&:email) + Jwallet::Demo::Catalog.buyers.map(&:email)
    expect(addresses).to all(end_with(".example"))
    expect(addresses.uniq).to eq(addresses)
  end
end
