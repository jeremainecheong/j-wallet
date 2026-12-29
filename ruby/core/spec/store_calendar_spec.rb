# frozen_string_literal: true

RSpec.describe Store::Calendar do
  let(:store) do
    { time_zone: "America/New_York", slot_minutes: 15, prep_minutes: 10, slot_limit: nil, days_ahead: 1, closed_dates: [],
      hours: { "mon" => [[480, 720], [780, 1020]], "tue" => [[480, 1020]] } }
  end

  # 4 January 2027 is a Monday; New York is five hours behind.
  def ny(day, hour, minute = 0) = Time.utc(2027, 1, day, hour + 5, minute)
  def at(now, busy: [], **changes) = described_class.new(store.merge(changes), now:, busy:)
  def clock(times) = times.map { (it.getutc - (5 * 3600)).strftime("%H:%M") }

  it "knows when it closes, and when it opens next" do
    expect(at(ny(4, 9)).closes_at).to eq(ny(4, 12))
    expect(at(ny(4, 12)).closes_at).to be_nil
    expect(at(ny(4, 12)).opens_at).to eq(ny(4, 13))
    expect(at(ny(5, 18)).opens_at).to eq(ny(11, 8))
    expect(at(ny(4, 7), closed_dates: ["2027-01-04"]).opens_at).to eq(ny(5, 8))
    expect(at(ny(4, 9), hours: {}).opens_at).to be_nil
  end

  it "says when an order placed now is ready, while there is time to make it" do
    expect(at(ny(4, 9, 3)).soonest).to eq(ny(4, 9, 13))
    expect(at(ny(4, 11, 50)).soonest).to eq(ny(4, 12))
    expect(at(ny(4, 11, 51)).soonest).to be_nil
    expect(at(ny(4, 7, 59)).soonest).to be_nil
  end

  it "takes orders just before midnight when it stays open past it" do
    hours = described_class::DAYS.to_h { [it, [[0, 1440]]] }
    late = ny(5, 0) - 300
    expect(at(late, hours:).soonest).to eq(ny(5, 0, 5))
    expect(at(late, hours:, closed_dates: ["2027-01-05"]).soonest).to be_nil
  end

  it "offers times on the quarter hour, never before it can be ready" do
    today, tomorrow = at(ny(4, 15, 58)).days
    expect(today.date.iso8601).to eq("2027-01-04")
    expect(clock(today.slots)).to eq(%w[16:15 16:30 16:45 17:00])
    expect(clock(tomorrow.slots).values_at(0, -1)).to eq(%w[08:15 17:00])
    expect(at(ny(4, 7), days_ahead: 0, prep_minutes: 0).days.first.slots.first).to eq(ny(4, 8))
  end

  it "keeps a full time from the next customer" do
    busy = [ny(4, 9, 15), ny(4, 9, 20), ny(4, 9, 30)]
    calendar = at(ny(4, 9, 8), busy:, slot_limit: 2)
    expect(clock(calendar.days.first.slots).first(2)).to eq(%w[09:30 09:45])
    expect(calendar.soonest).to eq(ny(4, 9, 30))
    expect(calendar.offers?(ny(4, 9, 30))).to be(true)
    expect(calendar.offers?(ny(4, 9, 15))).to be(false)
    expect(calendar.offers?(ny(4, 9, 31))).to be(false)
  end

  it "follows the wall clock when the clocks change" do
    # On 14 March 2027 New York goes from 02:00 to 03:00.
    hours = { "sun" => [[60, 300]] }
    spring = Time.utc(2027, 3, 14, 5, 30)
    times = at(spring, hours:, prep_minutes: 0, slot_minutes: 60, days_ahead: 0).days.first.slots
    expect(times).to eq([6, 7, 8, 9].map { Time.utc(2027, 3, 14, it) })
  end

  it "works in zones that are not on the hour" do
    # Kathmandu is 5:45 ahead.
    calendar = at(Time.utc(2027, 1, 4, 2), time_zone: "Asia/Kathmandu", hours: { "mon" => [[540, 600]] }, days_ahead: 0)
    minutes = [30, 45, 60, 75]
    expect(calendar.days.first.slots).to eq(minutes.map { Time.utc(2027, 1, 4, 3) + (it * 60) })
  end
end
