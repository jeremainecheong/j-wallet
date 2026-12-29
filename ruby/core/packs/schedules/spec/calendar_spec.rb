# frozen_string_literal: true

RSpec.describe Schedules::Calendar do
  def dates(first, every, count, until_on: nil)
    schedule = { first_on: Date.iso8601(first), every:, until_on: until_on && Date.iso8601(until_on) }
    day = schedule[:first_on] - 1
    Array.new(count) { day && (day = described_class.after(schedule, day)) }.map(&:to_s)
  end

  it "keeps the last day of a month without drifting" do
    expect(dates("2027-01-31", "MONTH", 4)).to eq(%w[2027-01-31 2027-02-28 2027-03-31 2027-04-30])
    expect(dates("2028-11-30", "MONTH", 4)).to eq(%w[2028-11-30 2028-12-30 2029-01-30 2029-02-28])
  end

  it "counts weeks and fortnights over a new year" do
    expect(dates("2026-12-25", "WEEK", 3)).to eq(%w[2026-12-25 2027-01-01 2027-01-08])
    expect(dates("2026-12-25", "FORTNIGHT", 3)).to eq(%w[2026-12-25 2027-01-08 2027-01-22])
  end

  it "ends after the last date, and after once" do
    expect(dates("2027-01-01", "WEEK", 3, until_on: "2027-01-08")).to eq(["2027-01-01", "2027-01-08", ""])
    expect(dates("2027-01-01", "ONCE", 2)).to eq(["2027-01-01", ""])
  end

  it "finds the next date from any day" do
    schedule = { first_on: Date.new(2027, 1, 31), every: "MONTH", until_on: nil }
    expect(described_class.after(schedule, Date.new(2027, 2, 27))).to eq(Date.new(2027, 2, 28))
    expect(described_class.after(schedule, Date.new(2027, 2, 28))).to eq(Date.new(2027, 3, 31))
  end

  it "is nine in the morning where the owner lives, summer and winter", :db do
    winter, summer = [Date.new(2027, 1, 15), Date.new(2027, 7, 15)].map { described_class.morning(db, it, "America/New_York") }
    expect([winter.utc.hour, summer.utc.hour]).to eq([14, 13])
    expect(described_class.morning(db, Date.new(2027, 1, 15), "Asia/Singapore").utc.hour).to eq(1)
    expect { described_class.morning(db, Date.today, "Mars/Base") }.to raise_error(Schedules::InvalidRequest)
    expect { described_class.morning(db, Date.today, "x'; --") }.to raise_error(Schedules::InvalidRequest)
  end
end
