# frozen_string_literal: true

require "jwallet/core/topup_messages"

RSpec.describe Jwallet::Core::TopupMessages do
  # The sweep that starts automatic top-ups reads each of these from the message.
  it "tells the orchestrator everything a payment is started with" do
    attempt = { "attempt_id" => "a-1", "kind" => "topup", "order_id" => nil, "amount_minor" => 5_000, "currency" => "USD",
                "capture_method" => "automatic", "stripe_payment_method_id" => "pm_1", "stripe_customer_id" => "cus_1",
                "payment_type" => "card", "recurring" => "RENEWAL", "created_at" => "2026-12-29T00:00:00Z" }
    message = Object.new.extend(described_class).send(:attempt_proto, attempt)

    expect(message).to have_attributes(**attempt.except("amount_minor", "currency", "order_id").transform_keys(&:to_sym))
    expect(message.amount).to have_attributes(amount_minor: 5_000, currency: "USD")
  end
end
