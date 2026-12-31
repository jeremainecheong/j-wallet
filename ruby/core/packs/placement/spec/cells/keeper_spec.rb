# frozen_string_literal: true

require_relative "cells"

RSpec.describe Placement::Keeper, :cells, :db do
  let(:said) { [] }
  # What the examples change as they go.
  let(:world) { { now: 0.0, busy: 0.9 } }
  let(:keeper) do
    say = ->(event, **facts) { said << [event, facts] }
    described_class.new(db, busy: -> { world[:busy] }, clock: -> { world[:now] }, say:)
  end
  let(:shops) { Array.new(3) { shop_in("a") } }

  before do
    CellHelpers.dbs.each_value { |db| db[described_class::LOAD].delete }
    clean
    says("b", 0.2)
    says("c", 0.4)
  end

  after { clean }

  def clean = CellHelpers.dbs.each_value { |db| [described_class::SHOPS, described_class::ARRIVALS].each { db[it].delete } }

  def says(cell, busy, at: Time.now)
    load = CellHelpers.dbs[cell][described_class::LOAD]
    load.insert_conflict(target: :cluster, update: { busy:, at: }).insert(cluster: cell, busy:, at:)
  end

  def plans = db[described_class::SHOPS].select_hash(:merchant_id, :wanted)

  # The first shop sells the most, the last one the least.
  def sell = shops.each_with_index { |shop, i| (3 - i).times { order("a", shop, 100) } }

  def look(times: 1)
    times.times do
      world[:now] += described_class::EVERY + 0.1
      keeper.tick
    end
  end

  it "waits out a short rush, then sends shops to where there is room" do
    sell
    look(times: 3)
    expect(plans).to be_empty

    look
    expect(plans).not_to be_empty
    expect(said.map(&:first).uniq).to eq(%w[balance.sent])
    expect(db[described_class::SHOPS].select_map(%i[automatic reason]).uniq).to eq([[true, "a was 90% busy"]])
  end

  it "makes no further decision while a shop is on its way" do
    sell
    look(times: 4)
    before = plans
    look(times: 10)
    expect(plans).to eq(before)
  end

  it "does not promise the same room twice" do
    sell
    CellHelpers.dbs["b"][described_class::ARRIVALS].insert(merchant_id: SecureRandom.uuid, busy: 0.3, expires_at: Time.now + 60)
    says("c", 0.5)
    look(times: 4)
    expect(plans.values).not_to include("c")
    expect(said.sum { |_, facts| facts[:share].to_f }).to be <= 0.05 + 1e-9
  end

  it "sends nobody to a cell that has not said lately how it is" do
    sell
    says("b", 0.0, at: Time.now - 60)
    says("c", 0.0, at: Time.now - 60)
    look(times: 4)
    expect(plans).to be_empty
    expect(said.last.first).to eq("balance.stuck")
  end

  it "leaves a shop where it is that cannot move" do
    sell
    allow_any_instance_of(Placement::Plan).to receive(:blockers).and_return(["payouts"]) # rubocop:disable RSpec/AnyInstance
    look(times: 4)
    expect(plans).to be_empty
  end

  it "brings a shop home when it is quiet, and only what it sent away itself" do
    old = Time.now - described_class::STAY - 1
    shops.first(2).zip([true, false]).each do |merchant_id, automatic|
      db[described_class::SHOPS].insert(merchant_id:, cluster: "b", wanted: "b", automatic:, decided_at: old)
    end
    # Both live there, as after a switch.
    allow(Placement::Plan).to receive(:all).and_return([])
    look
    expect(plans.values.uniq).to eq(%w[b])

    world[:busy] = 0.1
    look(times: 5)
    expect(plans).to eq(shops[0] => "a", shops[1] => "b")
  end

  it "forgets a shop that has been home for long" do
    old = Time.now - described_class::STAY - 1
    db[described_class::SHOPS].insert(merchant_id: shops[0], cluster: "b", wanted: "a", automatic: true, decided_at: old)
    world[:busy] = 0.1
    look
    expect(plans).to be_empty
  end
end
