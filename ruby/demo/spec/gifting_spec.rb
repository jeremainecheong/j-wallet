# frozen_string_literal: true

RSpec.describe Jwallet::Demo::Gifting do
  let(:script) { Jwallet::Demo::Script.new(ends_at: Time.utc(2026, 12, 29, 4, 30)) }
  let(:agenda) { [] }
  let(:builder) do
    instance_double(Jwallet::Demo::Builder).tap do |double|
      allow(double).to receive(:later) { |day, _hour, lane, &work| agenda << [day, lane, work] }
    end
  end
  let(:world) { instance_double(Jwallet::Demo::World, buyers: Jwallet::Demo::Catalog.buyers.to_h { [it.slug, {}] }) }
  let(:actions) { instance_double(Jwallet::Demo::Actions, world:, buy_gift_card: "code", save_gift_card: nil) }

  def play(gifting = described_class.new(builder, actions, script))
    (0..script.days).each { gifting.plan(it) }
    agenda.shift.last.call while agenda.any?
  end

  it "sells a card after its shop started, and has all but the newest two saved" do
    first = script.days - described_class::GIFTS.map(&:first).max
    expect(described_class::SHOPS.values.max).to be < first
    play
    expect(actions).to have_received(:buy_gift_card).exactly(described_class::GIFTS.size + 1).times
    expect(actions).to have_received(:save_gift_card).exactly(described_class::GIFTS.size - 1).times
  end

  it "has one waiting for the visitor" do
    play
    expect(actions).to have_received(:save_gift_card).with(Jwallet::Demo::Catalog::INES, "code")
  end

  it "saves nothing when the shop sold nothing" do
    allow(actions).to receive(:buy_gift_card).and_return(nil)
    play
    expect(actions).not_to have_received(:save_gift_card)
  end
end
