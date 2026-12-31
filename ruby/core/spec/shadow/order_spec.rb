# frozen_string_literal: true

require "jwallet/shadow"

RSpec.describe Jwallet::Shadow::Order do
  let(:order) { described_class.new(workers: 6) }
  let(:done) { Queue.new }

  def finished = Array.new(done.size) { done.pop }

  it "keeps the order of calls about one thing" do
    50.times { |i| order.add(keys: ["wallet"], reads: false) { done << i if sleep(rand / 1000) } }
    order.finish
    # finish leaves out what had not begun, so this is how far they came.
    expect(finished).to eq([*0...(50 - order.left_out)])
  end

  it "runs calls about different things side by side" do
    both = Queue.new
    %w[a b].each do |name|
      order.add(keys: [name], reads: false) do
        both << name
        100.times { sleep(0.002) if both.size < 2 }
        done << both.size
      end
    end
    sleep(0.05)
    order.finish
    expect(finished).to eq([2, 2])
  end

  it "lets reads pass each other and holds a change until they are through" do
    gate = Queue.new
    2.times { |i| order.add(keys: ["shop"], reads: true) { done << "read #{i}" if gate.pop } }
    order.add(keys: ["shop"], reads: false) { done << "change" }
    sleep(0.02)
    expect(done).to be_empty
    2.times { gate << true }
    sleep(0.05)
    order.finish
    expect(finished.last).to eq("change")
  end

  it "runs a call that names nothing alone, after all before it and before all after it" do
    order.add(keys: ["a"], reads: false) { done << "before" if sleep(0.02) }
    order.alone { done << "alone" }
    order.add(keys: ["b"], reads: true) { done << "after" }
    sleep(0.1)
    order.finish
    expect(finished).to eq(%w[before alone after])
  end

  it "leaves out what has not begun when time is up, but never a second look at a difference" do
    order.add(keys: ["a"], reads: false) { sleep(0.05) && order.alone { done << "again" } }
    order.add(keys: ["a"], reads: false) { done << "late" }
    sleep(0.01)
    order.finish
    expect(finished).to eq(["again"])
    expect(order.left_out).to eq(1)
  end

  it "says when something in it broke" do
    failing = lambda do
      order.alone { raise "no" }
      order.finish
    end
    expect(&failing).to output(/shadow: RuntimeError: no/).to_stderr
    expect(order.broken).to be_a(RuntimeError)
  end
end
