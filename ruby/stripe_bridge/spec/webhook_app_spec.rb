# frozen_string_literal: true

require "rack/test"
require "sequel"
require_relative "spec_helper"

RSpec.describe Jwallet::StripeBridge::WebhookApp do
  include Rack::Test::Methods

  let(:secret) { "whsec_test_secret" }
  let(:store) do
    Class.new do
      attr_reader :ids

      def initialize = @ids = []

      def record(stored, payload:)
        raise "payload missing" if payload.empty?
        return false if @ids.include?(stored.stripe_event_id)

        @ids << stored.stripe_event_id
        true
      end
    end.new
  end
  let(:dispatched) { [] }
  let(:dispatcher) do
    instance_double(Jwallet::StripeBridge::Dispatcher).tap do |d|
      allow(d).to receive(:dispatch) { |e| dispatched << e }
    end
  end
  let(:logger) { Logger.new(File::NULL) }
  let(:app) { described_class.new(secret:, store:, dispatcher:, logger:) }
  let(:payload) do
    JSON.generate(id: "evt_123", object: "event", type: "payment_intent.succeeded", account: nil,
                  data: { object: { id: "pi_123", object: "payment_intent",
                                    metadata: { jwallet_attempt_id: "att-1" } } })
  end

  def signed_post(body, secret_to_sign = secret)
    ts = Time.now.to_i
    sig = Stripe::Webhook::Signature.compute_signature(Time.at(ts), body, secret_to_sign)
    header "Stripe-Signature", "t=#{ts},v1=#{sig}"
    post "/stripe/webhooks", body, "CONTENT_TYPE" => "application/json"
  end

  it "refuses an oversized body before checking its signature" do
    signed_post("x" * (described_class::MAX_BODY + 1))
    expect(last_response.status).to eq(413)
    expect(store.ids).to be_empty
  end

  it "stores a correctly signed event once and dispatches it" do
    signed_post(payload)
    expect(last_response.status).to eq(200)
    expect(JSON.parse(last_response.body)).to eq("received" => true, "duplicate" => false)
    expect(store.ids).to eq(["evt_123"])
    expected = {
      "stripe_event_id" => "evt_123", "type" => "payment_intent.succeeded", "object_id" => "pi_123", "account" => nil,
      "object" => { "id" => "pi_123", "object" => "payment_intent", "metadata" => { "jwallet_attempt_id" => "att-1" } }
    }
    expect(dispatched.map(&:to_input)).to eq([expected])
  end

  it "acknowledges a redelivered event without storing it twice" do
    2.times { signed_post(payload) }
    expect(JSON.parse(last_response.body)["duplicate"]).to be(true)
    expect(store.ids).to eq(["evt_123"])
    # Dispatching again is harmless (the workflow id dedupes) and heals a lost hand-off.
    expect(dispatched.size).to eq(2)
  end

  it "still answers 200 when Temporal is unreachable, leaving the event to the sweeper" do
    allow(dispatcher).to receive(:dispatch).and_raise(Temporalio::Error::RPCError.new("down", code: 14, raw_grpc_status: nil))
    signed_post(payload)
    expect(last_response.status).to eq(200)
    expect(store.ids).to eq(["evt_123"])
  end

  it "rejects a bad signature" do
    signed_post(payload, "whsec_wrong")
    expect(last_response.status).to eq(400)
    expect(store.ids).to be_empty
    expect(dispatched).to be_empty
  end

  it "keeps the Connect account of an event" do
    body = JSON.generate(id: "evt_9", object: "event", type: "account.updated", account: "acct_1",
                         data: { object: { id: "acct_1", object: "account" } })
    signed_post(body)
    expect(dispatched.first.account).to eq("acct_1")
  end
end
