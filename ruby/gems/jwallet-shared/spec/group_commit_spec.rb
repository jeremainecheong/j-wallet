# frozen_string_literal: true

require "jwallet/shared"

RSpec.describe Jwallet::Shared::GroupCommit do
  def together(requests, group) = requests.map { |request| Thread.new { group.submit(request) } }.map(&:value)

  it "answers everyone with their own answer, in fewer groups than requests" do
    sizes = Queue.new
    group = described_class.new { |requests| (sizes << requests.size) && sleep(0.005) && requests.map { it * 2 } }
    expect(together((1..200).to_a, group)).to eq((1..200).map { it * 2 })
    expect(sizes.size).to be < 100
    expect(group.waiting).to eq(0)
  end

  it "makes a lone request wait for nobody" do
    group = described_class.new { |requests| requests }
    expect(group.submit(:alone)).to eq(:alone)
  end

  it "raises an answer that is an error to the one who asked, and an error of the work to everyone" do
    group = described_class.new { |requests| requests.map { it.odd? ? ArgumentError.new(it.to_s) : it } }
    expect(group.submit(2)).to eq(2)
    expect { group.submit(3) }.to raise_error(ArgumentError, "3")

    broken = described_class.new { sleep(0.005) && raise(IOError, "gone") }
    errors = Array.new(3) { |n| Thread.new { broken.submit(n) rescue $! } }.map(&:value) # rubocop:disable Style
    expect(errors).to all(be_a(IOError))
  end

  it "goes on after a leader is killed" do
    group = described_class.new(lanes: 1) { |requests| requests.include?(:stuck) ? sleep : requests }
    stuck = Thread.new { group.submit(:stuck) }
    sleep(0.01) until stuck.status == "sleep"
    waiting = Thread.new { group.submit(:next) }
    sleep(0.01) until group.waiting == 1
    stuck.kill.join
    expect(waiting.value).to eq(:next)
  end

  it "never has the same key in two groups at once" do
    busy = Hash.new(0)
    lock = Mutex.new
    clashes = 0
    group = described_class.new(lanes: 3, key: :first.to_proc) do |requests|
      keys = requests.map(&:first).uniq
      lock.synchronize { keys.each { |key| clashes += 1 if (busy[key] += 1) > 1 } }
      sleep(0.001)
      lock.synchronize { keys.each { busy[it] -= 1 } }
      requests
    end
    requests = Array.new(300) { [it % 10, it] }
    expect(together(requests, group)).to eq(requests)
    expect(clashes).to eq(0)
  end

  it "finds the size the work can take within the target" do
    slow = described_class.new(lanes: 1, most: 256, target: 0.02) { |requests| sleep(requests.size * 0.001) && requests }
    3.times { together((1..150).to_a, slow) }
    expect(slow.limit).to be_between(8, 45)

    fast = described_class.new(lanes: 1, most: 256, target: 1) { |requests| sleep(0.002) && requests }
    3.times { together((1..200).to_a, fast) }
    expect(fast.limit).to be > 32
  end

  describe ".in_halves" do
    it "costs the others nothing when the database will not take one" do
      answers = described_class.in_halves((1..9).to_a, name: :spec) do |some|
        raise("no 4") if some.include?(4)

        some.to_h { [it, it] }
      end
      expect(answers.keys).to eq([1, 2, 3, 5, 6, 7, 8, 9])
    end

    it "does not hammer a database that is away" do
      tries = 0
      work = -> { described_class.in_halves([1, 2], name: :spec) { (tries += 1) && raise(Sequel::DatabaseDisconnectError) } }
      expect(&work).to raise_error(Sequel::DatabaseDisconnectError)
      expect(tries).to eq(1)
    end

    it "does not try payment by payment while a server's clock is wrong" do
      tries = 0
      wrong = Sequel::DatabaseError.new("ERROR: remote wall time is too far ahead (600ms) to be trustworthy")
      expect { described_class.in_halves((1..8).to_a, name: :spec) { (tries += 1) && raise(wrong) } }.to raise_error(wrong)
      expect(tries).to eq(1)
    end
  end
end
