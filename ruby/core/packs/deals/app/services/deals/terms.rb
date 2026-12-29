# frozen_string_literal: true

module Deals
  # Which deals a shop may offer.
  module Terms
    PRICE = 500..50_000

    ITEM_LENGTH = 1..60
    PIECES = 2..50

    module_function

    def check!(currency:, price:, value:, item: nil, pieces: nil, paid_pieces: nil)
      raise InvalidRequest, "currency must be a three-letter ISO code" unless currency.to_s.match?(/\A[A-Z]{3}\z/)
      unless price.is_a?(Integer) && PRICE.cover?(price)
        raise InvalidRequest, "price must be between #{PRICE.min} and #{PRICE.max}"
      end
      unless value.is_a?(Integer) && value > price && value * 2 <= price * 3
        raise InvalidRequest, "value must be more than the price, and at most half as much again"
      end

      return { currency:, price:, value: } unless item

      { currency:, price:, value:, item: check_item!(item, pieces, paid_pieces, price:, value:), pieces:, paid_pieces: }
    end

    # value buys that many at the price of one, and price is what fewer of them cost.
    def check_item!(item, pieces, paid_pieces, price:, value:)
      name = item.to_s.strip
      raise InvalidRequest, "item must be 1 to 60 characters" unless ITEM_LENGTH.cover?(name.length)
      raise InvalidRequest, "pieces must be 2 to 50" unless PIECES.cover?(pieces) && (1...pieces).cover?(paid_pieces)
      raise InvalidRequest, "price and value do not match the number of pieces" unless
        (value % pieces).zero? && value / pieces * paid_pieces == price

      name
    end
    private_class_method :check_item!
  end
end
