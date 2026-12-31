# frozen_string_literal: true

require "json"
require_relative "events/shape"

module Jwallet
  module Shared
    # The shape of every event in Kafka, one JSON Schema file for each topic,
    # type and version: events/<topic>/<event_type>.v<schema_version>.json (ADR 0026).
    # Files for the outbox's topics describe the payload; the rest of the
    # message is events/shared/envelope.json. Files for any other topic
    # describe the whole message.
    #
    # The files are the truth here. Nothing asks the registry while running.
    module Events
      DIRECTORY = File.expand_path("../../../events", __dir__)
      OUTBOX_TOPICS = ["jwallet.payments.v1", "jwallet.ledger.v1"].freeze
      NAME = /\A(?<event_type>.+)\.v(?<version>\d+)\.json\z/

      module_function

      # What is wrong with an event, as a list of sentences; empty when it fits.
      # For the outbox's topics value is the payload, for others the message.
      def problems(topic:, event_type:, value:, schema_version: 1)
        shape = all[[topic, event_type, schema_version]]
        shape ? shape.problems(value) : ["#{topic} has no #{event_type} in version #{schema_version}"]
      end

      # {[topic, event_type, schema_version] => Shape}, read once.
      def all = @all ||= load(DIRECTORY)

      # {[topic, event_type, schema_version] => the schema of the whole
      # message}, each complete in itself: what the registry gets.
      def messages(directory = DIRECTORY)
        load(directory).to_h do |(topic, event_type, version), shape|
          whole = OUTBOX_TOPICS.include?(topic) ? enveloped(directory, shape.schema, event_type, version) : shape.schema
          [[topic, event_type, version], whole]
        end
      end

      def load(directory)
        Dir[File.join(directory, "jwallet.*", "*.json")].to_h do |path|
          name = NAME.match(File.basename(path)) or raise ArgumentError, "#{path} is not named <event_type>.v<version>.json"
          key = [File.basename(File.dirname(path)), name[:event_type], Integer(name[:version])]
          [key.freeze, Shape.new(resolve(directory, JSON.parse(File.read(path))))]
        end.freeze
      end

      # Puts shared shapes in place of the references to them.
      def resolve(directory, part)
        case part
        when Hash
          return resolve(directory, JSON.parse(File.read(File.join(directory, part["$ref"])))) if part.key?("$ref")

          part.transform_values { resolve(directory, it) }
        when Array then part.map { resolve(directory, it) }
        else part
        end
      end

      def enveloped(directory, payload, event_type, version)
        envelope = JSON.parse(File.read(File.join(directory, "shared", "envelope.json")))
        fields = envelope["properties"]
        fields["event_type"]["const"] = event_type
        fields["schema_version"]["const"] = version
        { **payload.slice("$schema", "title", "description", "deprecated"), **envelope.except("description"),
          "properties" => { **fields, "payload" => payload.except("$schema", "title", "description", "deprecated") } }
      end
      private_class_method :load, :resolve, :enveloped
    end
  end
end
