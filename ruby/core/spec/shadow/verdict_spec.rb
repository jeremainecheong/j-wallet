# frozen_string_literal: true

require "jwallet/shadow"

RSpec.describe Jwallet::Shadow::Verdict do
  let(:difference) { Jwallet::Shadow::Comparison::Difference.new(field: "answer.fee_minor", old: 30, new: 29) }
  let(:trial) { Struct.new(:results, :skipped, :timed_again) }

  def result(rpc = "OrdersService/GetOrder", differences: [], faithful: true, old_ms: 10.0, new_ms: 10.0)
    Jwallet::Shadow::Trial::Result.new(rpc:, reads: rpc.include?("/Get"), old_ms:, new_ms:, differences:, faithful:,
                                       again: false, code: 0)
  end

  # 12 kinds, 360 answers, half of them to calls that change something.
  def plenty(**) = Array.new(360) { result("OrdersService/#{it.even? ? 'Get' : 'Create'}#{it % 12}", **) }
  def verdict(results, **) = described_class.new(trial.new(results, {}, {}), **)

  it "is ready when plenty was asked and nothing differed" do
    expect(verdict(plenty)).to have_attributes(outcome: :ready, to_s: start_with("READY."))
  end

  it "is different after one difference, whatever else there is" do
    said = verdict(plenty << result(differences: [difference]), torn: "a gap")
    expect(said.outcome).to eq(:different)
    expect(said.to_s).to include("1 times OrdersService/GetOrder answer.fee_minor: 30 became 29")
  end

  it "is different when the books are, or do not balance" do
    expect(verdict(plenty, books: [difference]).outcome).to eq(:different)
    expect(verdict(plenty, balanced: false).outcome).to eq(:different)
  end

  it "says nothing after too few answers, too few kinds, too few changes or a gap" do
    one_kind = Array.new(400) { result("OrdersService/Create") }
    only_reads = Array.new(400) { |i| result("OrdersService/Get#{i % 12}") }
    few = [plenty.first(299), one_kind, only_reads]
    expect(few.map { verdict(it).outcome }).to all(eq(:unknown))
    expect(verdict(plenty, torn: "core started again")).to have_attributes(outcome: :unknown, to_s: include("core started again"))
  end

  it "says nothing when the running version itself answers a copy differently" do
    expect(verdict(plenty(faithful: false)).outcome).to eq(:unknown)
  end

  it "notices a call that became much slower, and not a little noise" do
    expect(verdict(plenty + Array.new(40) { result(old_ms: 20.0, new_ms: 45.0) }).to_h[:slower])
      .to eq([{ call: "OrdersService/GetOrder", old: 20.0, new: 45.0 }])
    expect(verdict(plenty + Array.new(40) { result(old_ms: 2.0, new_ms: 9.0) }).outcome).to eq(:ready)
  end

  it "lets through what somebody wrote down as meant, and that alone" do
    rule = described_class::Expected.new("OrdersService/*", "answer.fee_minor", "fees are cheaper now", 0)
    said = verdict(plenty << result(differences: [difference]), expected: [rule])
    expect(said.outcome).to eq(:ready)
    expect(said.to_s).to include("OrdersService/* answer.fee_minor, 1 times. fees are cheaper now")
    other = described_class::Expected.new("RefundsService/*", "answer.*", "refunds", 0)
    expect(verdict(plenty << result(differences: [difference]), expected: [other]).outcome).to eq(:different)
  end

  it "never puts a whole text in the report" do
    long = Jwallet::Shadow::Comparison::Difference.new(field: "answer.note", old: "Dinner with Grace on Friday evening", new: "")
    expect(verdict(plenty << result(differences: [long])).to_s).to include("\"Dinner with ...\" (35 characters)")
  end
end
