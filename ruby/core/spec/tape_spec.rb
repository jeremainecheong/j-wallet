# frozen_string_literal: true

require "jwallet/core/tape"

RSpec.describe Jwallet::Core::Tape do
  let(:time) { [0.0] }
  let(:tape) { described_class.new(most_bytes: 3_000, clock: -> { time.first }) }

  def entry(size = 500) = described_class::Entry.new(rpc: "GetOrder", request: "x" * size)
  def read(page = nil) = tape.read(tape_id: page&.tape_id.to_s, after: page&.next.to_i)

  it "keeps nothing until somebody reads, and forgets everything once they stop" do
    tape.add(entry)
    first = read
    expect(first.entries).to be_empty
    tape.add(entry)
    expect(read(first).entries.size).to eq(1)

    time[0] = described_class::LEASE + 1.0
    expect(tape).not_to be_recording
    tape.add(entry)
    later = read(first)
    expect(later.tape_id).not_to eq(first.tape_id)
    expect(later.entries).to be_empty
  end

  it "gives every call once, also when an answer to the reader was lost" do
    page = read
    2.times { tape.add(entry) }
    2.times { expect(read(page).entries.size).to eq(2) }
    following = read(page)
    tape.add(entry)
    expect(read(following).entries.size).to eq(1)
  end

  it "holds a bounded number of bytes and says how many calls it left out" do
    page = read
    10.times { tape.add(entry) }
    expect(read(page)).to have_attributes(lost: 6, entries: have_attributes(size: 4))
  end

  it "hands out pages gRPC can carry, and a call that is larger than a page by itself" do
    big = described_class.new
    page = big.read(tape_id: "", after: 0)
    3.times { big.add(entry(1_500_000)) }
    big.add(entry(2_500_000))
    sizes = []
    loop do
      page = big.read(tape_id: page.tape_id, after: page.next)
      sizes << page.entries.size
      break unless page.more
    end
    expect(sizes).to eq([1, 1, 1, 1])
  end
end
