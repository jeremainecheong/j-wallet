# frozen_string_literal: true

require "securerandom"
require "jwallet/shared/events/registry"

# What the registry really lets through. Needs one: make check-events.
RSpec.describe Jwallet::Shared::Events::Registry, skip: ENV["SCHEMA_REGISTRY_URL"] ? false : "SCHEMA_REGISTRY_URL is not set" do
  subject(:registry) { described_class.new(ENV.fetch("SCHEMA_REGISTRY_URL")) }

  let(:key) { ["spec-#{SecureRandom.hex(4)}", "thing.happened", 1] }
  let(:text) { { "type" => "string" } }
  let(:schema) do
    { "$schema" => "http://json-schema.org/draft-07/schema#", "type" => "object", "required" => %w[id amount note order],
      "properties" => {
        "id" => { "type" => "string", "format" => "uuid" }, "amount" => { "type" => "integer" },
        "note" => { "type" => %w[string null] },
        "reward" => { "type" => "integer" }, "tags" => { "type" => "array", "items" => text },
        "currency" => { "type" => "string", "pattern" => "^[A-Z]{3}$" }, "object" => { "type" => "string", "const" => "thing" },
        "order" => { "type" => "object", "required" => ["lines"], "properties" => {
          "lines" => { "type" => "integer" },
          "discount" => { "type" => %w[object null], "required" => ["code"], "properties" => { "code" => text } }
        } }
      } }
  end

  before { registry.publish(key => schema) }

  def after
    copy = Marshal.load(Marshal.dump(schema))
    yield copy, copy["properties"]
    registry.problems(key => copy)
  end

  { "a new optional field" => ->(_, fields) { fields["extra"] = { "type" => "string" } },
    "a new required field" => lambda { |shape, fields|
      fields["extra"] = { "type" => "string" }
      shape["required"] << "extra"
    },
    "a new field further in" => ->(_, fields) { fields["order"]["properties"]["extra"] = { "type" => "string" } },
    "promising an optional field" => ->(shape, _) { shape["required"] << "reward" },
    "promising it is never null" => ->(_, fields) { fields["note"] = { "type" => "string" } },
    "words and known values" => lambda { |_, fields|
      fields["note"].merge!("description" => "Hi", "x-values" => ["a"])
    } }.each do |name, change|
    it("allows #{name}") { expect(after(&change)).to eq([]) }
  end

  { "dropping a field" => ->(shape, fields) { shape["required"].delete(fields.delete("amount") && "amount") },
    "dropping an optional field" => ->(_, fields) { fields.delete("reward") },
    "renaming a field" => ->(_, fields) { fields["prize"] = fields.delete("reward") },
    "no longer promising a field" => ->(shape, _) { shape["required"].delete("amount") },
    "no longer promising one further in" => ->(_, fields) { fields["order"]["required"].clear },
    "no longer promising one in a nullable object" => lambda { |_, fields|
      fields["order"]["properties"]["discount"]["required"].clear
    },
    "another type" => ->(_, fields) { fields["amount"] = { "type" => "string" } },
    "another type for an optional field" => ->(_, fields) { fields["reward"] = { "type" => "string" } },
    "another type further in" => ->(_, fields) { fields["order"]["properties"]["lines"] = { "type" => "string" } },
    "another type in a list" => ->(_, fields) { fields["tags"]["items"] = { "type" => "integer" } },
    "null where there was none" => ->(_, fields) { fields["amount"] = { "type" => %w[integer null] } },
    "another constant" => ->(_, fields) { fields["object"]["const"] = "stuff" },
    "any text where there was a UUID" => ->(_, fields) { fields["id"].delete("format") },
    "any text where there was a pattern" => ->(_, fields) { fields["currency"].delete("pattern") } }.each do |name, change|
    it("refuses #{name}") { expect(after(&change)).not_to be_empty }
  end

  it "compares with every version, not just the last" do
    grown = schema.merge("properties" => schema["properties"].merge("extra" => text))
    expect(registry.publish(key => grown).size).to eq(1)
    expect(registry.publish(key => grown)).to eq([])
    expect(registry.problems(key => schema)).not_to be_empty
  end

  it "registers nothing when one of many is refused" do
    other = [key.first, "other.happened", 1]
    broken = schema.merge("required" => [])

    expect { registry.publish(other => schema, key => broken) }.to raise_error(described_class::Refused)
    expect(registry.publish(other => schema)).to eq([described_class.subject(*other)])
  end

  it "says so when there is no registry" do
    expect { described_class.new("http://127.0.0.1:1/x", wait: 0).publish({}) }.to raise_error(described_class::Unreachable)
  end
end
