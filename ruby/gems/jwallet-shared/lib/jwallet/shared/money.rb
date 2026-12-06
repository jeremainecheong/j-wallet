# frozen_string_literal: true

module Jwallet
  module Shared
    # An amount in integer minor units. Floats are rejected on purpose.
    Money = Data.define(:amount_minor, :currency) do
      def initialize(amount_minor:, currency:)
        raise ArgumentError, "amount_minor must be an Integer" unless amount_minor.is_a?(Integer)
        unless currency.is_a?(String) && currency.match?(/\A[A-Z]{3}\z/)
          raise ArgumentError,
                "currency must be a 3-letter ISO code"
        end

        super
      end

      def +(other) = with(amount_minor: amount_minor + same_currency!(other).amount_minor)
      def -(other) = with(amount_minor: amount_minor - same_currency!(other).amount_minor)
      def -@ = with(amount_minor: -amount_minor)
      def zero? = amount_minor.zero?
      def positive? = amount_minor.positive?
      def negative? = amount_minor.negative?
      def to_s = format("%<currency>s %<amount>.2f", currency:, amount: amount_minor / 100.0)

      private

      def same_currency!(other)
        raise ArgumentError, "currency mismatch: #{currency} vs #{other.currency}" unless other.currency == currency

        other
      end
    end
  end
end
