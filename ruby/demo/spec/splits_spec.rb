# frozen_string_literal: true

RSpec.describe Jwallet::Demo::Splits do
  let(:actions) { instance_double(Jwallet::Demo::Actions, balance: 1_000_00, order: "o-1", pay: nil, pay_request: nil) }
  let(:script) { Jwallet::Demo::Script.new(ends_at: Time.utc(2026, 12, 29, 4, 30)) }
  let(:agenda) { Hash.new { |hash, day| hash[day] = [] } }
  let(:builder) { instance_double(Jwallet::Demo::Builder) }

  before do
    allow(builder).to receive(:later) { |day, *, &work| agenda[day] << work }
    allow(actions).to receive(:ask) { |_, shares, **| shares.transform_values { "r-#{it}" } }
    splits = described_class.new(builder, actions, script)
    (0..script.days).each do |day|
      splits.plan(day)
      agenda.delete(day).to_a.each(&:call)
    end
  end

  it "leaves Ines two requests to answer and two friends to wait for" do
    expect(actions).to have_received(:ask).exactly(6).times
    expect(actions).to have_received(:pay_request).exactly(6).times
    expect(actions).to have_received(:pay_request).with(Jwallet::Demo::Catalog::INES, anything).once
  end

  it "plans nothing after the visitor arrives" do
    expect(agenda).to be_empty
  end

  it "splits a class that was really paid for" do
    ines = Jwallet::Demo::Catalog::INES
    expect(actions).to have_received(:pay).with(anything, ines, "Wheel throwing class", "o-1", 300_00, from_wallet: 0)
    expect(actions).to have_received(:ask).with(ines, anything, hash_including(order_id: "o-1", own_share: 75_00))
  end
end
