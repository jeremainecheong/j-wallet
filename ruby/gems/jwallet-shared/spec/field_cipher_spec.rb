# frozen_string_literal: true

require "jwallet/shared"

RSpec.describe Jwallet::Shared::FieldCipher do
  let(:old_key) { "k1:#{'a1' * 32}" }
  let(:new_key) { "k2:#{'b2' * 32}" }
  let(:cipher) { described_class.new(old_key) }

  it "round-trips text and never repeats a ciphertext" do
    sealed = cipher.encrypt("Zoë", context: "t.c:1")
    expect(sealed).to start_with("enc1.k1.")
    expect(sealed).not_to eq(cipher.encrypt("Zoë", context: "t.c:1"))
    expect(cipher.decrypt(sealed, context: "t.c:1")).to eq("Zoë")
  end

  it "refuses a value moved to another row, or changed" do
    sealed = cipher.encrypt("secret", context: "t.c:1")
    expect { cipher.decrypt(sealed, context: "t.c:2") }.to raise_error(described_class::Undecryptable)
    raw = sealed.split(".").last.unpack1("m0")
    raw.setbyte(-1, raw.getbyte(-1) ^ 1)
    expect { cipher.decrypt("enc1.k1.#{[raw].pack('m0')}", context: "t.c:1") }.to raise_error(described_class::Undecryptable)
  end

  it "reads old values after a new key is put in front" do
    sealed = cipher.encrypt("secret", context: "c")
    rotated = described_class.new("#{new_key},#{old_key}")
    expect(rotated.decrypt(sealed, context: "c")).to eq("secret")
    expect(rotated.encrypt("secret", context: "c")).to start_with("enc1.k2.")
    expect { described_class.new(new_key).decrypt(sealed, context: "c") }.to raise_error(described_class::Undecryptable, /k1/)
  end

  it "reads text stored before the column was encrypted" do
    expect(cipher.read("Zoë", context: "c")).to eq("Zoë")
    expect(cipher.read(nil, context: "c")).to be_nil
    expect(cipher.read(cipher.encrypt("Zoë", context: "c"), context: "c")).to eq("Zoë")
    expect { cipher.read(cipher.encrypt("Zoë", context: "c"), context: "d") }.to raise_error(described_class::Undecryptable)
  end

  it "tells which values still need the newest key" do
    sealed = cipher.encrypt("secret", context: "c")
    expect(cipher).to be_current(sealed)
    expect(described_class.new("#{new_key},#{old_key}")).not_to be_current(sealed)
    expect(cipher).not_to be_current("secret")
  end

  it "refuses missing or malformed keys" do
    ["", "k1", "k1:short", "k1:#{'zz' * 32}"].each do |keys|
      expect { described_class.new(keys) }.to raise_error(described_class::Misconfigured)
    end
  end
end
