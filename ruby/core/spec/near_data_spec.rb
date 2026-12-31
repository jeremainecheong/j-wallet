# frozen_string_literal: true

require "jwallet/core/near_data"

RSpec.describe Jwallet::Core::NearData do
  let(:health) { Grpc::Health::Checker.new }
  let(:answers) { [] }
  let(:db) do
    regions = Sequel.mock(host: "postgres")
    regions.fetch = ->(sql) { sql.include?("SHOW REGIONS") ? { n: 3 } : answers.shift }
    regions
  end
  let(:near) { described_class.new(health, -> { db }) }

  def led_from(*regions)
    leaders = regions.cycle.first(described_class::ROWS.size).map { %("region=#{it},zone=a") }
    { here: "ap-southeast-1", leaders: "{#{leaders.join(',')}}", read: 1 }
  end

  def said
    health.check(Grpc::Health::V1::HealthCheckRequest.new(service: described_class::SERVICE), nil).status
  end

  it "is near once every table of a payment is led from its own region" do
    answers.push(led_from("ap-southeast-5"), led_from("ap-southeast-1", "ap-southeast-5"), led_from("ap-southeast-1"))
    near.check
    expect(said).to eq(:NOT_SERVING)
    near.check
    expect(said).to eq(:NOT_SERVING)
    near.check
    expect(said).to eq(:SERVING)
  end

  it "does not send people abroad for one moment without an answer, but does when it lasts" do
    answers.push(led_from("ap-southeast-1"), Sequel::DatabaseError, Sequel::DatabaseError, led_from("ap-southeast-1"),
                 *[Sequel::DatabaseError] * described_class::PATIENCE)
    4.times { near.check }
    expect(said).to eq(:SERVING)
    described_class::PATIENCE.times { near.check }
    expect(said).to eq(:NOT_SERVING)
  end

  it "keeps asking while the database cannot be reached at first" do
    connections = [-> { raise Sequel::DatabaseConnectionError }, -> { db }]
    near = described_class.new(health, -> { connections.shift.call })
    answers.push(led_from("ap-southeast-1"))
    expect(near.check).to be(false)
    near.check
    expect(said).to eq(:SERVING)
  end

  it "is always near on a database without regions, such as this one" do
    near = described_class.new(health, -> { Jwallet::Core.db })
    expect(near.check).to eq(:no_regions)
    expect(said).to eq(:SERVING)
  end

  it "asks about tables that exist, with a key each of them takes" do
    described_class::ROWS.each do |table, key|
      expect(Jwallet::Core.db.fetch("SHOW RANGE FROM TABLE #{table} FOR ROW (#{key})").all.size).to eq(1)
    end
  end
end
