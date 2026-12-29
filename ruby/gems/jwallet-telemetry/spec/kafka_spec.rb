# frozen_string_literal: true

require "jwallet/telemetry/kafka"

RSpec.describe Jwallet::Telemetry::Kafka do
  it "records the lag of assigned partitions only" do
    partitions = { "0" => { "consumer_lag_stored" => 7 }, "1" => { "consumer_lag_stored" => -1 },
                   "-1" => { "consumer_lag" => 3 } }
    described_class.record("topics" => { "orders" => { "partitions" => partitions } })

    lags = Jwallet::Telemetry::Metrics::CONSUMER_LAG.values.select { |labels, _| labels[:topic] == "orders" }
    expect(lags).to eq({ topic: "orders", partition: "0" } => 7.0)
  end
end
