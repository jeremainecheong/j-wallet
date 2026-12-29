# frozen_string_literal: true

RSpec.describe Jwallet::Demo::BankMoney do
  let(:script) { Jwallet::Demo::Script.new(ends_at: Time.utc(2026, 12, 29, 4, 30)) }
  let(:agenda) { [] }
  let(:builder) do
    instance_double(Jwallet::Demo::Builder).tap do |double|
      allow(double).to receive(:later) { |day, hour, lane, &work| agenda << [script.time(day, hour), lane, work] }
      allow(double).to receive(:on) { |time, lane, &work| agenda << [time, lane, work] }
    end
  end
  let(:actions) { instance_double(Jwallet::Demo::Actions, link_bank: "bank-1", bank_top_up: { "status" => "PROCESSING" }) }

  # Plays one item of the agenda at its time.
  def play(item) = Jwallet::Demo::Timeline.at(item.first) { item.last.call }

  it "hears from the bank once the money has arrived, four business days later" do
    described_class.new(builder, actions, script).plan(script.days - 64)
    linking = agenda.shift
    play(linking)

    expect(actions).to have_received(:bank_top_up).with(Jwallet::Demo::Catalog::INES, "bank-1", 200_00)
    expect(agenda.first[0]).to be_between(linking.first + (4 * 86_400), linking.first + (8 * 86_400))
  end

  it "asks for nothing in a story too short for it" do
    short = Jwallet::Demo::Script.new(ends_at: Time.utc(2026, 12, 29, 4, 30), days: 8)
    bank_money = described_class.new(builder, actions, short)
    (0..8).each { |day| bank_money.plan(day) }
    expect(agenda).to be_empty
  end
end
