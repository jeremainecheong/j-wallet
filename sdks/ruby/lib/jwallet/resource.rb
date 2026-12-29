# frozen_string_literal: true

module JWallet
  # An object from the API. Fields read as methods (order.status) or with []
  # (order[:status]); use [] for a field Ruby already has a method for. A
  # field that is not there raises NoMethodError, or is nil with [].
  class Resource
    def self.wrap(value)
      case value
      when Hash then new(value)
      when Array then value.map { |item| wrap(item) }
      else value
      end
    end

    def initialize(fields)
      @fields = fields.to_h { |name, value| [name.to_s, Resource.wrap(value)] }.freeze
    end

    def [](name) = @fields[name.to_s]

    def key?(name) = @fields.key?(name.to_s)

    # Plain hashes and arrays with string keys, all the way down.
    def to_h = @fields.transform_values { |value| unwrap(value) }

    def ==(other) = other.is_a?(Resource) && to_h == other.to_h
    alias eql? ==
    def hash = to_h.hash

    def inspect = "#<JWallet::#{@fields.fetch('object', 'Resource')} #{to_h}>"

    def respond_to_missing?(name, include_private = false) = key?(name) || super

    def method_missing(name, *args)
      return super unless args.empty? && key?(name)

      self[name]
    end

    private

    def unwrap(value)
      case value
      when Resource then value.to_h
      when Array then value.map { |item| unwrap(item) }
      else value
      end
    end
  end
end
