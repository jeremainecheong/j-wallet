# frozen_string_literal: true

require "rack/test"
require_relative "../lib/jwallet/stripe_bridge/webhook_app"

RSpec.describe Jwallet::StripeBridge::WebhookApp do
  include Rack::Test::Methods

  let(:secret) { "whsec_test_secret" }
  let(:store) do
    Class.new do
      attr_reader :ids

      def initialize = @ids = []

      def record(event_id:, **)
        return false if @ids.include?(event_id)

        @ids << event_id
        true
      end
    end.new
  end
  let(:app) { described_class.new(secret:, store:) }
  let(:payload) do
    JSON.generate(id: "evt_123", object: "event", type: "payment_intent.succeeded",
                  data: { object: { id: "pi_123", object: "payment_intent" } })
  end

  def signed_post(body, secret_to_sign = secret)
    ts = Time.now.to_i
    sig = Stripe::Webhook::Signature.compute_signature(Time.at(ts), body, secret_to_sign)
    header "Stripe-Signature", "t=#{ts},v1=#{sig}"
    post "/stripe/webhooks", body, "CONTENT_TYPE" => "application/json"
  end

  it "stores a correctly signed event once" do
    signed_post(payload)
    expect(last_response.status).to eq(200)
    expect(JSON.parse(last_response.body)).to eq("received" => true, "duplicate" => false)
    expect(store.ids).to eq(["evt_123"])
  end

  it "acknowledges a redelivered event without storing it twice" do
    2.times { signed_post(payload) }
    expect(JSON.parse(last_response.body)["duplicate"]).to be(true)
    expect(store.ids).to eq(["evt_123"])
  end

  it "rejects a bad signature" do
    signed_post(payload, "whsec_wrong")
    expect(last_response.status).to eq(400)
    expect(store.ids).to be_empty
  end
end
