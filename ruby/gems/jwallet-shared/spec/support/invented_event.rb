# frozen_string_literal: true

# Invents a value that fits a schema (optional fields and nulls by chance),
# and ways to spoil it.
class InventedEvent
  PLAIN = { "string" => "words", "integer" => 7, "number" => 0.4, "boolean" => true }.freeze
  FORMATS = { "uuid" => "5f1d3a52-6c0b-4c57-9a43-0b7f3c1e2d10", "date" => "2027-01-31",
              "date-time" => "2027-01-31T10:00:00Z" }.freeze
  PATTERNS = { "^[A-Z]{3}$" => "USD", "^[a-z]{3}$" => "usd", "^[A-Z]{2}$" => "SG", "^[0-9]{4}-[0-9]{2}$" => "2027-01",
               "^[0-9]+\\.[0-9]{10}$" => "1798743047000000000.0000000000" }.freeze
  SPOILERS = [nil, "words", 7, 1.5, true, [], [nil], {}].freeze

  def initialize(random) = @random = random

  def make(schema)
    type, null = schema["type"]
    return nil if null && @random.rand(3).zero?

    case type
    when "object" then fields(schema).transform_values { make(it) }
    when "array" then Array.new(@random.rand(3)) { make(schema["items"]) }
    else plain(schema, type)
    end
  end

  # The value with one place in it changed, dropped or added to.
  def spoil(value)
    copy = Marshal.load(Marshal.dump(value))
    within = [copy]
    while @random.rand(2).zero? && (deeper = within.last.values.grep(Hash)).any?
      within << deeper.sample(random: @random)
    end
    key = within.last.keys.sample(random: @random)
    case @random.rand(3)
    when 0 then within.last.delete(key)
    when 1 then within.last["surprise"] = 1
    else within.last[key] = SPOILERS.sample(random: @random)
    end
    copy
  end

  private

  def fields(schema) = schema["properties"].select { |name, _| schema["required"].include?(name) || @random.rand(2).zero? }

  def plain(schema, type)
    schema["const"] || schema["x-values"]&.sample(random: @random) || FORMATS[schema["format"]] ||
      (schema["pattern"] ? PATTERNS.fetch(schema["pattern"]) : PLAIN.fetch(type))
  end
end
