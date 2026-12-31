# frozen_string_literal: true

require "jwallet/shadow"

RSpec.describe Jwallet::Shadow::Speed do
  let(:result) { Struct.new(:rpc, :old_ms, :new_ms) }

  def speed(pairs, **) = described_class.new(pairs.map { |old, new| result.new("GetOrder", old, new) }, **)

  it "notices a call that is slower nearly every time" do
    expect(speed(([[20.0, 45.0]] * 35) + ([[45.0, 20.0]] * 5)).slower).to eq([{ call: "GetOrder", old: 20.0, new: 45.0 }])
  end

  it "is not misled by a machine that is busy now and then, by few calls or by a little" do
    busy = Array.new(100) { it % 10 < 6 ? [30.0, 60.0] : [60.0, 30.0] }
    expect(speed(busy).slower).to be_empty
    expect(speed([[20.0, 90.0]] * 29).slower).to be_empty
    expect(speed([[2.0, 9.0]] * 50).slower).to be_empty
  end

  it "goes by the second look where there was one" do
    first = [[20.0, 45.0]] * 40
    expect(speed(first, again: { "GetOrder" => [[21.0, 20.0]] * 40 }).slower).to be_empty
    expect(speed(first, again: { "GetOrder" => [[21.0, 50.0]] * 40 }).slower).to eq([{ call: "GetOrder", old: 21.0, new: 50.0 }])
  end
end
