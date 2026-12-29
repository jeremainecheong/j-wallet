# frozen_string_literal: true

RSpec.describe Jwallet::Telemetry::Tracing do
  it "finds business ids in a message and in the message it wraps" do
    order = Struct.new(:id, :merchant_id).new("o1", "m1")
    response = Struct.new(:order, :payment_id).new(order, "p1")
    expect(described_class.ids(response))
      .to eq("jwallet.order_id" => "o1", "jwallet.merchant_id" => "m1", "jwallet.payment_id" => "p1")
  end

  it "takes ids only, never buyer or card details" do
    request = { "order_id" => "o1", "buyer_id" => "b1", "stripe_payment_method_id" => "pm_1", "email" => "a@b.co" }
    expect(described_class.ids(request)).to eq("jwallet.order_id" => "o1")
  end

  it "marks a failed span with a redacted message" do
    expect { described_class.in_span("work") { raise "no user ann@example.com" } }.to raise_error(RuntimeError)
    expect(SPANS.finished_spans.first.status.description).to eq("RuntimeError: no user [redacted]")
  end
end
