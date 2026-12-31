# frozen_string_literal: true

require "json_schemer"
require "jwallet/shared"
require_relative "support/invented_event"

RSpec.describe Jwallet::Shared::Events do
  def problems(payload, event_type: "payment.succeeded", topic: "jwallet.payments.v1", **)
    described_class.problems(topic:, event_type:, value: payload, **)
  end

  let(:id) { "5f1d3a52-6c0b-4c57-9a43-0b7f3c1e2d10" }
  let(:payment) do
    { payment_id: id, order_id: id, merchant_id: id, method: "WALLET", amount_minor: 450, fee_minor: 9, currency: "USD" }
  end

  it "finds nothing wrong with a good event, whether its keys are symbols or strings" do
    expect(problems(payment)).to eq([])
    expect(problems(payment.transform_keys(&:to_s))).to eq([])
    expect(problems(payment.merge(reward_minor: 100, payment_intent_id: nil))).to eq([])
  end

  it "says everything that is wrong, without repeating the values" do
    wrong = payment.merge(amount_minor: "450", currency: "usd", method: "BARTER", order_id: nil, tip: 1).except(:fee_minor)

    expect(problems(wrong)).to contain_exactly(
      "amount_minor is a String, not integer", "currency does not look like a ^[A-Z]{3}$",
      "method is none of WALLET, CARD, PREPAID", "order_id is null", "tip is not in the schema", "fee_minor is missing"
    )
  end

  it "looks inside the objects an event carries" do
    order = { "id" => id, "object" => "order", "amount" => 1, "currency" => "usd", "intent" => "capture", "created" => 1,
              "status" => "created", "merchant_reference" => "", "payment_link" => nil, "invoice" => nil,
              "discount" => { "code" => "TEN" } }

    expect(problems({ merchant_id: id, order: }, event_type: "order.created")).to eq(["order.discount.amount is missing"])
  end

  it "does not know events and versions that have no file" do
    expect(problems(payment, schema_version: 2)).to eq(["jwallet.payments.v1 has no payment.succeeded in version 2"])
    expect(problems(payment, event_type: "payment.imagined").size).to eq(1)
  end

  it "refuses a schema with a rule it would not check" do
    expect { described_class::Shape.new({ "type" => "integer", "minimum" => 0 }) }.to raise_error(ArgumentError, /minimum/)
    expect { described_class::Shape.new({ "type" => %w[integer string] }) }.to raise_error(ArgumentError, /type/)
  end

  # Readers check messages with other tools. Whatever fits here must fit
  # there, and whatever they would refuse must be refused here.
  it "agrees with another JSON Schema validator on every shape" do
    random = Random.new(RSpec.configuration.seed)
    invented = InventedEvent.new(random)
    described_class.messages.each do |(topic, event_type, version), message|
      theirs = JSONSchemer.schema(message)
      inside = described_class::OUTBOX_TOPICS.include?(topic)
      20.times do
        event = invented.make(message)
        ours = ->(whole) { problems(inside ? whole["payload"] : whole, event_type:, topic:, schema_version: version) }
        expect([ours.call(event), theirs.valid?(event)]).to eq([[], true]), "#{event_type}: #{event}"

        5.times do
          spoiled = inside ? event.merge("payload" => invented.spoil(event["payload"])) : invented.spoil(event)
          expect(ours.call(spoiled)).not_to be_empty, "#{event_type}: #{spoiled}" unless theirs.valid?(spoiled)
        end
      end
    end
  end

  it "puts the envelope around the outbox's events and leaves no reference behind" do
    message = described_class.messages.fetch(["jwallet.payments.v1", "order.created", 1])

    expect(message["properties"]).to include("event_id", "traceparent")
    expect(message["properties"].values_at("event_type", "schema_version")).to match(
      [hash_including("const" => "order.created"), hash_including("const" => 1)]
    )
    expect(message.dig("properties", "payload", "properties", "order", "required")).to include("merchant_reference")
    expect(JSON.generate(described_class.messages.values)).not_to include("$ref")
  end
end
