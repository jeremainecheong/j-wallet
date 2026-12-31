# frozen_string_literal: true

require "time"
require "google/protobuf"
require "google/protobuf/well_known_types"

module Jwallet
  module Shadow
    # A protobuf message as plain hashes, arrays and values, with moments in
    # time told apart from numbers and bytes from text.
    module Tree
      Moment = Data.define(:seconds) do
        def inspect = Time.at(seconds).utc.iso8601(3)
      end
      Blob = Data.define(:hex)
      # int64 fields that hold a time say so in their name.
      UNIX = { /_unix\z|\Aarrival_date\z/ => 1, /_unix_ms\z/ => 1_000, /_unix_nanos\z/ => 1_000_000_000 }.freeze

      module_function

      def of(message)
        return if message.nil?
        return Moment.new(message.seconds + (message.nanos / 1e9)) if message.is_a?(Google::Protobuf::Timestamp)

        message.class.descriptor.to_h { |field| [field.name, field(message, field)] }
      end

      def field(message, field)
        value = field.get(message)
        case value
        when Google::Protobuf::Map then value.to_h.transform_values { plain(it, field.subtype.lookup("value")) }
        when Google::Protobuf::RepeatedField then value.map { plain(it, field) }
        else field.has_presence? && !field.has?(message) ? nil : plain(value, field)
        end
      end

      def plain(value, field)
        case field.type
        when :message then of(value)
        when :bytes then Blob.new(value.unpack1("H*"))
        when :int64 then moment(value, field.name) || value
        else value
        end
      end

      # Zero says that there is no such moment.
      def moment(value, name)
        return if value.zero?

        _, unit = UNIX.find { |pattern, _| pattern.match?(name) }
        Moment.new(value / unit.to_f) if unit
      end

      # Every text in the tree.
      def texts(tree, found = [])
        case tree
        when Hash then tree.each_value { texts(it, found) }
        when Array then tree.each { texts(it, found) }
        when String then found << tree
        when Blob then found << tree.hex
        end
        found
      end

      # Changes every text in a message by the block, in place.
      def rewrite!(message, &)
        message.class.descriptor.each do |field|
          value = field.get(message)
          case value
          when Google::Protobuf::Map then value.each { |key, one| value[key] = rewritten(one, field.subtype.lookup("value").type, &) }
          when Google::Protobuf::RepeatedField then value.each_with_index { |one, i| value[i] = rewritten(one, field.type, &) }
          when nil then next
          else field.set(message, rewritten(value, field.type, &)) if %i[string bytes].include?(field.type) && !value.empty?
               rewrite!(value, &) if field.type == :message
          end
        end
        message
      end

      def rewritten(value, type, &)
        case type
        when :message then rewrite!(value, &)
        when :string then yield value
        when :bytes then [yield(value.unpack1("H*"))].pack("H*")
        else value
        end
      end
    end
  end
end
