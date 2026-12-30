# frozen_string_literal: true

require "json"

# What core writes, held to the file that the programs checking it are held to.
RSpec.describe LedgerLog do
  let(:vectors) { JSON.parse(File.read(File.expand_path("../../../../../test/ledger_log/vectors.json", __dir__))) }
  let(:entry) do
    written = vectors.fetch("entry")
    journal = written.fetch("journal").transform_keys(&:to_sym)
    seconds, micros = journal.delete(:created_at_micros).divmod(1_000_000)
    LedgerLog::Entry.new(journal.merge(created_at: Time.at(seconds, micros)),
                         written.fetch("postings").map { it.transform_keys(&:to_sym) }, bytes(written.fetch("salt")))
  end
  let(:tree) do
    leaves = Array.new(700) { it == 300 ? entry.leaf : LedgerLog::Merkle.leaf("entry #{it}") }
    stored = Object.new
    stored.define_singleton_method(:get) do |level, index|
      level.zero? ? leaves.fetch(index) : LedgerLog::Merkle.new(stored).join(level * 8, index)
    end
    LedgerLog::Merkle.new(stored)
  end

  def bytes(text) = text.unpack1("m0")

  it "writes an entry as test/ledger_log/vectors.json has it" do
    parts = vectors.dig("entry", "parts")
    expect(entry.parts.map(&:text)).to eq(parts.map { it["text"].b })
    expect(entry.parts.map(&:hash_value)).to eq(parts.map { bytes(it["hash"]) })
    expect(entry.leaf).to eq(bytes(vectors.dig("entry", "leaf")))
  end

  it "gives the roots and proofs that are there" do
    vectors.dig("tree", "roots").each { |size, root| expect(tree.root(size.to_i)).to eq(bytes(root)) }
    vectors.dig("tree", "inclusion").each do |proof|
      expect(tree.inclusion(proof["index"], proof["size"])).to eq(proof["path"].map { bytes(it) })
    end
    vectors.dig("tree", "consistency").each do |proof|
      expect(tree.consistency(proof["earlier"], proof["size"])).to eq(proof["path"].map { bytes(it) })
    end
  end
end
