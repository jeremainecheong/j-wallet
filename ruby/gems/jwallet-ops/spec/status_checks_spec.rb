# frozen_string_literal: true

RSpec.describe Jwallet::Ops::Queries::StatusChecks, :db do
  it "gives staff what the last check found" do
    name = "spec-#{SecureRandom.hex(4)}"
    row = { name:, level: "OPERATIONAL", reading: "DEGRADED", causes: Sequel.lit("ARRAY['5 emails, late', 'x']") }
    admin[Sequel[:status][:components]].insert(row)
    found = described_class.new(ops_db).list.find { it[:name] == name }
    expect(found).to include(level: "OPERATIONAL", reading: "DEGRADED", causes: ["5 emails, late", "x"], checked_at: be_a(Time))
  ensure
    admin[Sequel[:status][:components]].where(name:).delete
  end
end
