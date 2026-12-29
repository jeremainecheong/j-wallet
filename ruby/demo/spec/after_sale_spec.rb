# frozen_string_literal: true

RSpec.describe Jwallet::Demo::AfterSale do
  let(:actions) { instance_double(Jwallet::Demo::Actions, answer_dispute: nil) }
  let(:open) { [] }
  let(:agenda) { Hash.new { |hash, day| hash[day] = [] } }
  let(:builder) { instance_double(Jwallet::Demo::Builder) }
  let(:shop) { Jwallet::Demo::Catalog.shop("fern-and-field") }
  let(:sale) { Struct.new(:status, :shop).new("CAPTURED", shop) }
  let(:event) { Struct.new(:twist).new("disputed") }

  before do
    allow(builder).to receive(:later) { |day, *, &work| agenda[day] << work }
    allow(actions).to receive(:dispute) { Object.new.tap { open << it } }
    allow(actions).to receive(:accept_dispute) { open.delete(it) }
    allow(actions).to receive(:decide_dispute) { |dispute, _| open.delete(dispute) }
  end

  # An open dispute more would pause the instant payouts a visitor may want to try.
  it "leaves no dispute open that came by chance" do
    after_sale = described_class.new(builder, actions, Random.new(1), last_day: 60)
    40.times { after_sale.follow(sale, event, it + 18) }
    (0...60).each { |day| agenda.delete(day).to_a.each(&:call) }

    expect(actions).to have_received(:dispute).at_least(20).times
    expect(open).to be_empty
  end
end
