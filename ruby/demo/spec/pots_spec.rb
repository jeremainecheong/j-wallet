# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe Jwallet::Demo::Pots do
  let(:world) { instance_double(Jwallet::Demo::World, buyers: { "ines.calder" => {} }) }
  let(:actions) do
    instance_double(Jwallet::Demo::Actions, balance: 1_000_00, round_up: nil, move_round_ups: nil, plan_ahead: nil,
                                            set_budget: nil, world:)
  end
  let(:script) { Jwallet::Demo::Script.new(ends_at: Time.utc(2026, 12, 29, 4, 30)) }
  let(:agenda) { Hash.new { |hash, day| hash[day] = [] } }
  let(:builder) { instance_double(Jwallet::Demo::Builder) }
  let(:held) { Hash.new(0) }

  before do
    allow(builder).to receive(:later) { |day, *, &work| agenda[day] << work }
    allow(actions).to receive(:open_pot) { |_, name, **| name }
    allow(actions).to receive(:save_up) { |_, pot, amount, out: false| held[pot] += out ? -amount : amount }
    pots = described_class.new(builder, actions, script)
    (0..script.days).each do |day|
      pots.plan(day)
      agenda.delete(day).to_a.each(&:call)
    end
  end

  it "leaves one goal reached, one on its way and one without a goal" do
    expect(held).to eq("Lisbon in May" => 1_600_00, "New bike" => 650_30, "Rainy day" => 155_00)
  end

  it "waits a day when the money is not there yet" do
    allow(actions).to receive(:save_up).and_raise(Identity::LimitExceeded.new("funds_not_cleared", "Not yet"))
    pots = described_class.new(builder, actions, script)
    first = script.days - 112
    pots.plan(first)
    agenda.delete(first).each(&:call)
    expect(agenda.keys).to eq([first + 1])
  end

  it "opens every pot on her first day when the story is shorter than they are old" do
    short = Jwallet::Demo::Script.new(ends_at: Time.utc(2026, 12, 29, 4, 30), days: 45)
    allow(world).to receive(:buyers).and_return({}, { "ines.calder" => {} })
    pots = described_class.new(builder, actions, short)
    agenda.clear
    2.times { |day| pots.plan(day) }
    expect(agenda.keys).to eq([1])
    agenda[1].each(&:call)
    expect(actions).to have_received(:open_pot).exactly(6).times
  end

  it "plans the rent and a weekly deposit from tomorrow on" do
    ines = Jwallet::Demo::Catalog::INES
    expect(actions).to have_received(:plan_ahead)
      .with(ines, 420_00, hash_including(every: "MONTH", first_on: Date.new(2027, 1, 1)))
    expect(actions).to have_received(:plan_ahead)
      .with(ines, 50_00, every: "WEEK", first_on: Date.new(2027, 1, 1), pot_id: "Lisbon in May")
  end

  it "rounds purchases up into the rainy day pot" do
    expect(actions).to have_received(:round_up).once.with(Jwallet::Demo::Catalog::INES, "Rainy day", 2)
    expect(actions).to have_received(:move_round_ups).at_least(80).times
  end
end
