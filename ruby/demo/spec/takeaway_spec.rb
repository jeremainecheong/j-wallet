# frozen_string_literal: true

RSpec.describe Jwallet::Demo::Takeaway do
  it "names the audience's time zone" do
    zones = [0, 28_800, 7200, -10_800, 19_800].map { described_class.zone(it) }
    expect(zones).to eq(%w[UTC Asia/Singapore Etc/GMT-2 Etc/GMT+3 UTC])
    expect { zones.each { TZInfo::Timezone.get(it) } }.not_to raise_error
    expect(TZInfo::Timezone.get("Etc/GMT-2").observed_utc_offset).to eq(7200)
  end

  it "has a picture of the shop and of everything it sells" do
    names = ["shop", *Jwallet::Demo::Shelf::ITEMS.keys].map { |name| name.downcase.gsub(/[^a-z0-9]+/, "-") }
    expect(names.map { File.join(Jwallet::Demo::Shelf::PHOTOS, "#{it}.webp") }).to all(satisfy { File.exist?(it) })
  end
end
