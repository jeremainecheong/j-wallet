# frozen_string_literal: true

RSpec.describe Staff::Shifts, :db do
  let(:merchant) { new_merchant }
  let(:harbour) { Locations.save(db, merchant_id: merchant, name: "Harbour")[:id] }
  let(:market) { Locations.save(db, merchant_id: merchant, name: "Market")[:id] }
  let(:wren) { Staff.save(db, merchant_id: merchant, name: "Wren", pin: "4821")[:id] }
  let(:now) { Time.now.floor }

  before { described_class.set_settings(db, merchant_id: merchant, clock: true, share_tips: false) }

  def clock_in(location_id = nil) = described_class.clock_in(db, merchant_id: merchant, staff_id: wren, location_id:)
  def list(from: now - 86_400, to: now + 60, **) = described_class.list(db, merchant_id: merchant, from:, to:, **)

  def save(from, to, **)
    described_class.save(db, merchant_id: merchant, staff_id: wren, changed_by: nil, started_at: now - (from * 3600),
                             ended_at: to && (now - (to * 3600)), **)
  end

  it "keeps one open shift, wherever they clock in" do
    first = clock_in(harbour)
    expect(clock_in(harbour)[:id]).to eq(first[:id])
    second = clock_in(market)
    expect(list.map { [it[:id], it[:ended_at].nil?, it[:name]] })
      .to eq([[second[:id], true, "Wren"], [first[:id], false, "Wren"]])
    expect(described_class.working(db, merchant_id: merchant)).to eq(wren => second[:started_at])
    expect(described_class.clock_out(db, staff_id: wren)).to include(id: second[:id], ended_at: be_a(Time))
    expect(described_class.clock_out(db, staff_id: wren)).to be_nil
    expect(list(location_id: harbour).map { it[:id] }).to eq([first[:id]])
  end

  it "makes one shift of two taps at once" do
    wren
    threads = Array.new(4) { Thread.new { clock_in } }
    expect(threads.map { it.value[:id] }.uniq.size).to eq(1)
  end

  it "does nothing for a shop that does not track hours" do
    described_class.set_settings(db, merchant_id: merchant, clock: false, share_tips: false)
    expect { clock_in }.to raise_error(Staff::Refused) { expect(it.code).to eq("staff_clock_off") }
    expect { described_class.set_settings(db, merchant_id: merchant, clock: false, share_tips: true) }
      .to raise_error(Staff::InvalidRequest)
  end

  it "lets times be corrected, never into something impossible" do
    shift = save(8, 4)
    expect(save(9, 4, id: shift[:id])[:started_at]).to eq(now - (9 * 3600))
    [[5, 3], [10, 8], [7, 6], [12, 1], [5, nil]].each do |from, to|
      expect { save(from, to) }.to raise_error(Staff::InvalidRequest, /already/)
    end
    [[1, 1], [1, 2], [-1, nil], [1, -1], [40, 10]].each { |from, to| expect { save(from, to) }.to raise_error(Staff::InvalidRequest) }
    save(4, nil)
    expect(list.size).to eq(2)
    expect { described_class.delete(db, merchant_id: new_merchant, id: shift[:id]) }.to raise_error(Staff::NotFound)
    described_class.delete(db, merchant_id: merchant, id: shift[:id])
    expect(list.size).to eq(1)
    Staff.remove(db, merchant_id: merchant, id: wren)
    expect(described_class.working(db, merchant_id: merchant)).to be_empty
  end

  it "keeps the place of a shift after that place closed" do
    Locations.save(db, merchant_id: merchant, name: "Mill Lane")
    shift = save(8, 4, location_id: harbour)
    Locations.close(db, merchant_id: merchant, id: harbour)
    expect(save(8, 5, location_id: harbour, id: shift[:id])[:location_id]).to eq(harbour)
    expect { save(3, 2, location_id: harbour) }.to raise_error(Locations::NotFound)
  end

  it "needs a place when the shop has some, and counts only the time asked for" do
    harbour
    expect { save(8, 4) }.to raise_error(Staff::InvalidRequest, /where/)
    shift = save(8, 4, location_id: harbour)
    expect(described_class.seconds(shift, now - (6 * 3600), now)).to eq(2 * 3600)
    expect { list(from: now - (36 * 86_400)) }.to raise_error(Staff::InvalidRequest)
  end
end
