# frozen_string_literal: true

require "jwallet/telemetry/kafka"

RSpec.describe Jwallet::Telemetry::Kafka do
  def record(partitions)
    described_class.record("topics" => { "orders" => { "partitions" => partitions } })
    Jwallet::Telemetry::Metrics::CONSUMER_LAG.values.filter_map do |labels, lag|
      [labels[:partition], lag] if labels[:topic] == "orders"
    end.to_h
  end

  it "records what is not processed yet, by what the last owner committed until it has done some itself" do
    lags = record("0" => { "consumer_lag_stored" => 7, "consumer_lag" => 9, "fetch_state" => "active" },
                  "1" => { "consumer_lag_stored" => -1, "consumer_lag" => 4, "fetch_state" => "active" },
                  "-1" => { "consumer_lag" => 3 })

    expect(lags).to eq("0" => 7.0, "1" => 4.0)
  end

  it "says 0 for a partition that another consumer took over" do
    record("0" => { "consumer_lag_stored" => 500, "fetch_state" => "active" })

    expect(record("0" => { "consumer_lag_stored" => 500, "fetch_state" => "none" })).to include("0" => 0.0)
  end
end
