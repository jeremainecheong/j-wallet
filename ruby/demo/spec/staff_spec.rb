# frozen_string_literal: true

RSpec.describe Jwallet::Demo::Staff do
  let(:takeaway) { instance_double(Jwallet::Demo::Takeaway, queue: [order], move: nil) }
  let(:now) { Time.now + 60 }
  let(:order) { { id: "o1", stage: "NEW", asap: true, buyer_id: nil, created_at: now - 40, paid_at: now - 30, prep_minutes: 10 } }

  def work(role: "buyer", staff: described_class.new(takeaway, crowd_ids: ["maya"]))
    yield staff if block_given?
    staff.work(role:, now:)
    takeaway
  end

  it "serves a visitor's order quickly" do
    expect(work).to have_received(:move).with("o1", "PREPARING")
  end

  it "leaves it to visitors who are behind the counter themselves" do
    expect(work(role: "merchant")).not_to have_received(:move)
  end

  it "takes its time over everyone else's" do
    expect(work { |staff| staff.expect("o1") }).not_to have_received(:move)
    order.update(buyer_id: "maya", paid_at: now - 300)
    expect(work).to have_received(:move).with("o1", "PREPARING")
  end

  it "does not start tomorrow's order today" do
    order.update(buyer_id: "maya", paid_at: now - 300, asap: false, pickup_at: now + 86_400)
    expect(work).not_to have_received(:move)
  end
end
