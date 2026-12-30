# frozen_string_literal: true

RSpec.describe Jwallet::Demo::Burst::Pace do
  let(:pace) { described_class.new(most: 8, usual: 2.0) }

  it "opens up one at a time and halves when others are kept waiting" do
    4.times { pace.heard(3.0) }
    expect(pace.limit).to eq(6)
    pace.heard(40.0)
    expect(pace.limit).to eq(3)
    3.times { pace.heard(40.0) }
    expect(pace.limit).to eq(1)
    20.times { pace.heard(3.0) }
    expect(pace.limit).to eq(8)
  end

  it "never lets more run than there is room for" do
    running = Queue.new
    seen = Queue.new
    threads = Array.new(6) do
      Thread.new do
        pace.pass do
          running << true
          seen << running.size
          sleep 0.01
          running.pop
        end
      end
    end
    threads.each(&:join)
    expect(Array.new(seen.size) { seen.pop }.max).to eq(2)
  end
end
