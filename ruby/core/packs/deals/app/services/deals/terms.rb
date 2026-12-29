# frozen_string_literal: true

module Deals
  # Which deals a shop may offer.
  module Terms
    PRICE = 500..50_000

    module_function

    def check!(currency:, price:, value:)
      raise InvalidRequest, "currency must be a three-letter ISO code" unless currency.to_s.match?(/\A[A-Z]{3}\z/)
      unless price.is_a?(Integer) && PRICE.cover?(price)
        raise InvalidRequest, "price must be between #{PRICE.min} and #{PRICE.max}"
      end
      unless value.is_a?(Integer) && value > price && value * 2 <= price * 3
        raise InvalidRequest, "value must be more than the price, and at most half as much again"
      end

      { currency:, price:, value: }
    end
  end
end
