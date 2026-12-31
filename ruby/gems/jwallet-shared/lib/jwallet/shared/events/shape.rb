# frozen_string_literal: true

module Jwallet
  module Shared
    module Events
      # Checks a value against one event's schema, before it becomes JSON. It
      # runs inside every payment, so a schema is turned into nested lambdas
      # once, and a good event costs microseconds.
      #
      # It is stricter than the schema's readers are told to be: a field the
      # schema does not name is a mistake here, or readers would find out about
      # it before the registry does. x-values lists what a field can say today,
      # and may grow; readers must expect values they do not know.
      class Shape
        FORMATS = { "uuid" => /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/, "date" => /\A\d{4}-\d\d-\d\d\z/,
                    "date-time" => /\A\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d+)?(Z|[+-]\d\d:\d\d)\z/ }.freeze
        # A keyword that is not checked here would be a promise nobody keeps.
        KEYWORDS = %w[$schema title description type deprecated required properties items format pattern const x-values].freeze
        TYPES = {
          "string" => ->(value) { value.is_a?(String) || value.is_a?(Symbol) },
          "integer" => ->(value) { value.is_a?(Integer) },
          "number" => ->(value) { value.is_a?(Integer) || value.is_a?(Float) },
          "boolean" => ->(value) { value == true || value == false }, # rubocop:disable Style/MultipleComparison
          "object" => ->(value) { value.is_a?(Hash) },
          "array" => ->(value) { value.is_a?(Array) }
        }.freeze

        attr_reader :schema

        def initialize(schema)
          @schema = schema
          @check = compile(schema)
        end

        def problems(value)
          found = []
          @check.call(value, "", found)
          found
        end

        private

        def compile(schema)
          unknown = schema.keys - KEYWORDS
          raise ArgumentError, "cannot check #{unknown.join(', ')}" if unknown.any?

          type, *others = Array(schema.fetch("type"))
          known = TYPES.key?(type) && [[], ["null"]].include?(others)
          raise ArgumentError, "a type is one of #{TYPES.keys.join(', ')}, or that and null" unless known

          nullable = others.any?
          right = TYPES[type]
          inside = contents(type, schema)
          lambda do |value, path, found|
            next found << "#{name(path)} is null" if value.nil? && !nullable
            next if value.nil?
            next found << "#{name(path)} is a #{value.class}, not #{type}" unless right.call(value)

            inside&.call(value, path, found)
          end
        end

        def contents(type, schema)
          case type
          when "object" then fields(schema)
          when "array" then items(schema)
          else plain(schema)
          end
        end

        def fields(schema)
          checks = schema.fetch("properties").transform_values { compile(it) }
          required = schema.fetch("required").freeze
          lambda do |value, path, found|
            present = 0
            value.each do |key, field|
              key = key.name if key.is_a?(Symbol)
              check = checks[key] or next found << "#{name(path, key)} is not in the schema"
              check.call(field, "#{path}.#{key}", found)
              present += 1
            end
            next if present == checks.size

            required.each { |key| found << "#{name(path, key)} is missing" unless value.key?(key) || value.key?(key.to_sym) }
          end
        end

        def items(schema)
          check = compile(schema.fetch("items"))
          ->(value, path, found) { value.each_with_index { |item, i| check.call(item, "#{path}[#{i}]", found) } }
        end

        def plain(schema)
          rules = [looks(schema), says(schema)].compact
          return if rules.empty?

          lambda do |value, path, found|
            value = value.name if value.is_a?(Symbol)
            rules.each { it.call(value, path, found) }
          end
        end

        def looks(schema)
          like = schema["format"] || schema["pattern"] or return
          pattern = schema["format"] ? FORMATS.fetch(like) : Regexp.new(like)
          ->(value, path, found) { found << "#{name(path)} does not look like a #{like}" unless pattern.match?(value) }
        end

        def says(schema)
          values = schema["x-values"] || (schema.key?("const") ? [schema["const"]] : return)
          ->(value, path, found) { found << "#{name(path)} is none of #{values.join(', ')}" unless values.include?(value) }
        end

        # Values stay out of these sentences: they are logged, and events name people.
        def name(path, key = nil)
          full = key ? "#{path}.#{key}" : path
          full.empty? ? "the event" : full.delete_prefix(".")
        end
      end
    end
  end
end
