# frozen_string_literal: true

RSpec.describe Jwallet::Demo::Bills do
  let(:script) { Jwallet::Demo::Script.new(ends_at: Time.utc(2026, 12, 29, 4, 30)) }
  let(:agenda) { [] }
  let(:builder) do
    instance_double(Jwallet::Demo::Builder).tap do |double|
      allow(double).to receive(:later) { |day, _hour, lane, &work| agenda << [day, lane, work] }
    end
  end
  let(:actions) { instance_double(Jwallet::Demo::Actions, db: nil) }

  def plan(script) = (0..script.days).each { |day| described_class::Clerk.new(builder, actions, script).plan(day) }

  it "writes every invoice and quote on its day" do
    plan(script)
    expect(agenda.map(&:first)).to match_array([1] + described_class::PLANS.map { script.days - it[:days_left] })
  end

  it "leaves out what a shorter story has no room for" do
    plan(Jwallet::Demo::Script.new(ends_at: Time.utc(2026, 12, 29, 4, 30), days: 8))
    expect(agenda.size).to eq(1 + described_class::PLANS.count { it[:days_left] < 8 })
  end

  it "leaves everything but a first look to a later day, because a day under way takes no more" do
    same_day = described_class::PLANS.flat_map { it[:steps] }.select { |wait, *| wait.zero? }
    expect(same_day.map { it[1] }.uniq).to eq([:look])
  end

  it "bills nobody whose address could be real" do
    expect(described_class::PLANS.map { it[:email] }).to all(end_with(".example"))
  end
end
