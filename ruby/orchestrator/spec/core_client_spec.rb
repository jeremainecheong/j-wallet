# frozen_string_literal: true

require "json"
require_relative "../lib/jwallet/orchestrator/core_client"

# Shapes of core's generated messages, for when the real ones are not loaded.
module Jwallet
  module Core
    module V1
      %i[ApplyPaymentIntentRequest MarkOutcomeUnknownRequest FailCardPaymentRequest ApplyStripeEventRequest].each do |name|
        unless const_defined?(name)
          const_set(name, Struct.new(:attempt_id, :payment_intent_json, :source, :reason, :code, :message,
                                     :stripe_event_id, keyword_init: true))
        end
      end
    end
  end
end

RSpec.describe Jwallet::Orchestrator::CoreClient do
  let(:attempt) do
    Struct.new(:attempt_id, :status, :payment_intent_id, :created_at)
          .new("att-1", :CARD_PAYMENT_STATUS_CAPTURED, "pi_1", "2026-12-29T08:00:00Z")
  end
  let(:response) { Struct.new(:attempt).new(attempt) }
  let(:stub_class) do
    # Records requests the way CardPaymentsService::Stub would receive them.
    Class.new do
      attr_reader :requests
      attr_accessor :response

      def initialize = @requests = []

      %i[apply_payment_intent mark_outcome_unknown fail_card_payment apply_stripe_event].each do |rpc|
        define_method(rpc) do |req|
          @requests << [rpc, req]
          response.is_a?(Exception) ? raise(response) : response
        end
      end
    end
  end
  let(:stub) do
    fake = stub_class.new
    fake.response = response
    fake
  end
  let(:client) { described_class.new(stub:) }

  it "sends the PaymentIntent as JSON and returns the attempt as a Hash" do
    result = client.apply_payment_intent(attempt_id: "att-1", payment_intent: { "id" => "pi_1", "status" => "succeeded" },
                                         source: "api")
    expect(result).to eq("attempt_id" => "att-1", "status" => "CAPTURED", "payment_intent_id" => "pi_1",
                         "created_at" => "2026-12-29T08:00:00Z")
    rpc, req = stub.requests.last
    expect([rpc, req.attempt_id, req.source]).to eq([:apply_payment_intent, "att-1", "api"])
    expect(JSON.parse(req.payment_intent_json)).to eq("id" => "pi_1", "status" => "succeeded")
  end

  it "returns nil when core says the event concerned no card attempt" do
    stub.response = Struct.new(:attempt).new(nil)
    expect(client.apply_stripe_event(stripe_event_id: "evt_1")).to be_nil
  end

  it "fails without retry on a precondition error and lets other errors retry" do
    precondition = Class.new(StandardError) { def code = 9 }
    unavailable = Class.new(StandardError) { def code = 14 }
    stub.response = precondition.new("already has a PaymentIntent")
    expect { client.fail_card_payment(attempt_id: "a", code: "x", message: "y") }
      .to raise_error(Temporalio::Error::ApplicationError) { |e|
        expect([e.type, e.retryable?]).to eq(["CoreFailedPrecondition", false])
      }

    stub.response = unavailable.new("core down")
    expect { client.mark_outcome_unknown(attempt_id: "a", reason: "r") }.to raise_error(unavailable)
  end
end
