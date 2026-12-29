# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe Jwallet::Demo::Passes do
  let(:actions) do
    instance_double(Jwallet::Demo::Actions, balance: 1_000_00, send_money: nil, leave: nil, take_a_break: nil,
                                            ready_to_use: %w[a b c d], use_pass: nil, switch_plan: nil)
  end
  let(:script) { Jwallet::Demo::Script.new(ends_at: Time.utc(2026, 12, 29, 4, 30)) }
  let(:agenda) { Hash.new { |hash, day| hash[day] = [] } }
  let(:builder) { instance_double(Jwallet::Demo::Builder) }
  let(:joined) { [] }
  let(:renewals) { [] }
  let(:today) { [] }
  let(:ines) { Jwallet::Demo::Catalog::INES }

  before do
    allow(builder).to receive(:later) { |day, hour, *, &work| agenda[day] << [hour, work] }
    allow(actions).to receive(:offer_plan) { |_, name:, **| name }
    allow(actions).to receive(:subscribe) { |buyer, plan, by:, **| (joined << [buyer, plan, by]).size }
    quote = Struct.new(:due_today).new(28_00)
    allow(actions).to receive(:ways_to_switch).and_return([{ plan: { id: "Daily paper" }, now: quote }])
    allow(actions).to receive(:renew_subscriptions) { renewals << today.last }
    passes = described_class.new(builder, actions, script)
    (0..script.days).each do |day|
      today << day
      passes.plan(day)
      agenda.delete(day).to_a.sort_by(&:first).each { |_, work| work.call }
    end
  end

  it "opens every plan and gives each one members" do
    expect(joined.map { it[1] }.uniq).to match_array(described_class::PLANS.map { it.terms.fetch(:name) })
    expect(joined.map { it.first(2) }).to eq(joined.map { it.first(2) }.uniq)
  end

  it "gives Ines one from her balance, one on its free days and one she pauses" do
    expect(joined.select { |buyer, *| buyer == ines }.map { it.drop(1) })
      .to eq([["Daily paper", "WALLET"], ["Record of the month", "WALLET"], ["Book club", "CARD"]])
    expect(actions).to have_received(:take_a_break).with(anything, 2).once
  end

  it "leaves two members without the money for their next payment" do
    expect(actions).to have_received(:send_money).with(anything, Jwallet::Demo::Catalog::MAYA, 1_000_00 - 400).twice
  end

  it "has members of the small pass move to the large one, and nobody has both" do
    expect(actions).to have_received(:switch_plan)
      .with(anything, anything, "Daily paper", at: "NOW", due_today: 28_00).at_least(2).times
    both = joined.select { |_, plan, _| ["Daily paper", "Local paper"].include?(plan) }.map(&:first)
    expect(both).to eq(both.uniq)
  end

  it "brings members in for their newspaper, and leaves today's to the visitor" do
    expect(actions).to have_received(:use_pass).at_least(80).times
    expect(actions).to have_received(:ready_to_use).with(Jwallet::Demo::Catalog.crowd).at_most(described_class::VISITS.size).times
  end

  it "renews what is due three times a day" do
    expect(renewals.tally.values.uniq).to eq([3])
  end
end
