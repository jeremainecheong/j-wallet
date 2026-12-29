# frozen_string_literal: true

require "jwallet/shared"

RSpec.describe Jwallet::Shared::NameIndex do
  let(:old_key) { "k1:#{'a1' * 32}" }
  let(:new_key) { "k2:#{'b2' * 32}" }

  def index(keys) = described_class.new(Jwallet::Shared::FieldCipher.new(keys))

  it "splits a name into words the way people type them" do
    expect(described_class.words(" Zoë  O'Brien-Tan ")).to eq(%w[zoe obrien tan])
    expect(described_class.words("O’Brien")).to eq(%w[obrien])
    expect(described_class.words("...")).to eq([])
  end

  it "finds a word whatever its accents or case, and says nothing of the word" do
    stored = index(old_key).tokens("Zoë", "Tan")
    expect(stored).to all(match(/\Ak1\.\h{32}\z/))
    expect(stored).to include(*index(old_key).lookups("ZOE").first)
    expect(stored).to match_array(index(old_key).lookups("tan zoe").first)
    expect(stored & index(old_key).lookups("Zo").first).to be_empty
    expect(index(new_key).tokens("Zoe").first.split(".").last).not_to eq(index(old_key).tokens("Zoe").first.split(".").last)
  end

  it "looks names up under every listed key, and knows which tokens are old" do
    stored = index(old_key).tokens("Zoe")
    rotated = index("#{new_key},#{old_key}")
    expect(rotated.lookups("zoe")).to include(stored)
    expect([rotated.current?(stored), rotated.current?(rotated.tokens("Zoe")), rotated.current?(nil)]).to eq([false, true, false])
  end

  it "looks nothing up for text without a word" do
    expect(index(old_key).lookups("--")).to eq([])
  end
end
