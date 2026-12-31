# frozen_string_literal: true

require "json"

RSpec.describe Placement::Follower do
  let(:written) { [] }
  let(:copy) do
    log = written
    Object.new.tap do |it|
      it.define_singleton_method(:through) { |_part| "10.0" }
      it.define_singleton_method(:apply) { |_part, through:, changes:, **| log << [through, changes.transform_values { |c| c[:written] }] }
    end
  end
  let(:follower) { described_class.new(nil, copy, part: "sales") }

  before do
    # Nothing listens and nothing writes but what the examples call.
    allow(follower).to receive_messages(listen: nil, write: nil)
    allow(Placement::Whose).to receive(:new).and_return(instance_double(Placement::Whose, shops?: true))
    follower.start
  end

  def bytes(value) = "\\x#{JSON.generate(value).unpack1('H*')}"
  def change(at, amount) = follower.send(:take, "balances", bytes(["x"]), bytes({ after: { amount: }, mvcc_timestamp: at }))
  def resolved(at) = follower.send(:take, nil, nil, bytes({ resolved: at }))
  def catch_up = follower.send(:catch_up, *follower.send(:heard))

  it "writes changes only when everything up to a moment has arrived" do
    change("11.0", 1)
    catch_up
    expect(written).to be_empty

    change("13.0", 3)
    change("11.5", 2)
    resolved("12.0")
    catch_up
    expect(written).to eq([["12.0", { "ledger.balances" => [{ "amount" => 2 }] }]])
  end

  it "does not go back when the feed repeats itself" do
    change("11.0", 1)
    change("12.0", 2)
    resolved("12.0")
    catch_up
    change("11.0", 1)
    resolved("13.0")
    catch_up
    expect(written.flat_map { |_, changes| changes.values.flatten }).to eq([{ "amount" => 2 }])
  end
end
