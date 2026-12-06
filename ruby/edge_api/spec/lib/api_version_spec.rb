# frozen_string_literal: true

RSpec.describe ApiVersion do
  it "defaults to the latest version and refuses unknown ones" do
    expect(described_class.resolve(nil)).to eq(described_class::LATEST)
    expect { described_class.resolve("1999-01-01") }.to raise_error(described_class::Unknown)
  end

  it "downgrades a response through every newer change, newest first" do
    rename = described_class::Change.new("merchant_reference was reference", lambda { |o|
      o.except("merchant_reference").merge("reference" => o["merchant_reference"])
    })
    cents = described_class::Change.new("amount was a string", ->(o) { o.merge("amount" => o["amount"].to_s) })
    changes = { "2026-01-01" => [], "2026-06-01" => [cents], "2026-12-01" => [rename] }
    order = { "object" => "order", "amount" => 5, "merchant_reference" => "r" }

    expect(described_class.downgrade(order, to: "2026-12-01", changes:)).to eq(order)
    expect(described_class.downgrade(order, to: "2026-06-01",
                                            changes:)).to eq("object" => "order", "amount" => 5, "reference" => "r")
    expect(described_class.downgrade(order, to: "2026-01-01",
                                            changes:)).to eq("object" => "order", "amount" => "5", "reference" => "r")
  end
end
