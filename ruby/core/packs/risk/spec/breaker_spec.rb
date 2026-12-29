# frozen_string_literal: true

require_relative "../../../spec/spec_helper"

RSpec.describe Risk::Breaker do
  it "stops asking after five failures in a row, and tries again five seconds later" do
    now = 0
    breaker = described_class.new(clock: -> { now })
    asked = 0
    failing = lambda do
      breaker.run do
        asked += 1
        raise "down"
      end
    rescue StandardError => e
      e.class
    end

    expect(Array.new(5) { failing.call }).to all(eq(RuntimeError))
    expect(Array.new(50) { failing.call }).to all(eq(described_class::Open))
    expect(asked).to eq(5)

    now = 5.1
    expect(breaker.run { :fine }).to eq(:fine)
    expect(failing.call).to eq(RuntimeError)
    expect(breaker.run { :fine }).to eq(:fine)
  end
end
