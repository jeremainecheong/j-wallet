# frozen_string_literal: true

RSpec.describe LedgerLog::Merkle do
  # The definition in RFC 9162, section 2.1.1, written as it is there.
  def mth(leaves)
    return leaves.first if leaves.size == 1

    k = 1
    k *= 2 while k * 2 < leaves.size
    described_class.parent(mth(leaves[0...k]), mth(leaves[k..]))
  end

  # Hashes as the log stores them: every eighth level.
  def store(leaves)
    found = Hash.new { |known, (level, index)| known[[level, index]] = mth(leaves[index * (256**level), 256**level]) }
    Object.new.tap { |stored| stored.define_singleton_method(:get) { |level, index| found[[level, index]] } }
  end

  let(:leaves) { Array.new(1100) { described_class.leaf("entry #{it}") } }
  let(:tree) { described_class.new(store(leaves)) }
  let(:sizes) { [1, 2, 3, 7, 8, 255, 256, 257, 511, 512, 513, 1000, 1100] }

  it "gives the root the standard defines, at every size" do
    sizes.each { expect(tree.root(it)).to eq(mth(leaves.first(it))) }
  end

  it "has the published root of the reference tree" do
    # The test data of Certificate Transparency's own implementations.
    data = ["", "00", "10", "2021", "3031", "40414243", "5051525354555657", "606162636465666768696a6b6c6d6e6f"]
    reference = data.map { described_class.leaf([it].pack("H*")) }
    expect(described_class.new(store(reference)).root(8).unpack1("H*"))
      .to eq("5dc9da79a70659a9ad559cb701ded9a2ab9d823aad2f4960cfe370eff4604328")
  end

  it "proves an earlier tree with no more hashes than the standard allows" do
    sizes.combination(2) do |earlier, size|
      expect(tree.consistency(earlier, size).size).to be <= Math.log2(size).ceil + 1
    end
  end
end
