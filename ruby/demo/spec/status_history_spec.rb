# frozen_string_literal: true

RSpec.describe Jwallet::Demo::StatusHistory do
  let(:days) { described_class.new(nil, ends_at: Time.utc(2026, 12, 29, 10)).days }

  it "accounts for every second of 90 days, and of today so far" do
    totals = Hash.new { |hash, day| hash[day] = [] }
    days.each { totals[it[:day]] |= [it.values_at(:operational_secs, :degraded_secs, :outage_secs).sum] }
    expect(totals.size).to eq(90)
    expect(totals.delete(Date.new(2026, 12, 29))).to eq([36_000])
    expect(totals.values.uniq).to eq([[86_400]])
  end

  it "remembers the bad mornings where they happened" do
    rough = days.reject { it[:operational_secs] >= 36_000 && it[:degraded_secs].zero? && it[:outage_secs].zero? }
    expect(rough.map { it[:component] }).to match_array(described_class::PAST.flat_map { it[:parts] })
    expect(rough.sum { it[:outage_secs] }).to eq(2 * 24 * 60)
  end
end
