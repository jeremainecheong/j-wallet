# frozen_string_literal: true

require "karafka/testing/rspec/helpers"
require_relative "../karafka"

RSpec.describe Jwallet::WebhookDispatcher::OutboxConsumer, :db do
  include Karafka::Testing::RSpec::Helpers

  subject(:consumer) { karafka.consumer_for("jwallet.payments.v1") }

  let(:merchant_id) { SecureRandom.uuid }

  def changefeed_message(event)
    JSON.generate(event_id: event.event_id, event_type: event.event_type, schema_version: 1,
                  partition_key: event.partition_key, payload: event.payload, created_at: Time.now.utc.iso8601)
  end

  it "records deliveries for each event and tolerates the same message twice" do
    endpoint = new_endpoint(merchant_id:)
    event = outbox_event(merchant_id:)
    2.times { karafka.produce(changefeed_message(event)) }
    karafka.produce(JSON.generate(after: nil))
    karafka.produce("not json")

    consumer.consume

    expect(db[Jwallet::WebhookDispatcher::Tables::DELIVERIES].where(endpoint_id: endpoint["id"]).count).to eq(1)
  end
end
