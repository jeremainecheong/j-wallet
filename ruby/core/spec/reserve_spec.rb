# frozen_string_literal: true

require "jwallet/core/server"

RSpec.describe Jwallet::Core::Reserve do
  subject(:reserve) { described_class.new(threads: 10, mode:, clock: -> { now }, dice: -> { dice }) }

  let(:mode) { "on" }
  let(:dice) { 0.5 }
  let(:clock) { [100.0] }

  def now = clock.first
  def call(name, &) = reserve.request_response(method: Struct.new(:name).new(name), &)
  def answered?(name) = call(name) { true }

  # Runs the block while that many payments are under way.
  def with(running, &)
    running.zero? ? yield : call(:pay_with_wallet) { with(running - 1, &) }
  end

  it "keeps the last fifth of the threads for what cannot wait" do
    with(7) { expect(answered?(:list_orders)).to be(true) }
    with(8) do
      expect { call(:list_orders) { true } }.to raise_error(GRPC::Unavailable) { expect(it.metadata).to include("error-code" => "busy") }
      expect(%i[pay_with_wallet get_order create_order list_saved_payment_methods check].map { answered?(it) }).to all(be(true))
    end
  end

  it "serves lists again a few at a time" do
    with(9) { answered?(:get_order) }
    clock[0] += 1
    expect { call(:list_orders) { true } }.to raise_error(GRPC::Unavailable)
    clock[0] += 1
    expect(answered?(:list_orders)).to be(true)
  end

  it "forgets a call that failed" do
    20.times { expect { call(:pay_with_wallet) { raise "no" } }.to raise_error("no") }
    expect(answered?(:list_orders)).to be(true)
  end

  context "when it only watches" do
    let(:mode) { "observe" }

    it "counts what it would have refused" do
      count = -> { Jwallet::Telemetry::Metrics::CORE_TURNED_AWAY.get(labels: { rpc: "list_orders", mode: "observe" }).to_i }
      expect { with(9) { expect(answered?(:list_orders)).to be(true) } }.to change(&count).by(1)
    end
  end

  context "with a mistake in it" do
    let(:dice) { raise "broken" }

    it "lets the call through" do
      with(9) { expect(answered?(:list_orders)).to be(true) }
    end
  end
end
