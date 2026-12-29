# frozen_string_literal: true

module PaymentLinks
  # What a link may cost, and what a buyer may pay for it.
  module Pricing
    module_function

    # Returns the price columns, or raises InvalidRequest. 0 and nil both mean not given.
    def check!(pricing:, amount:, minimum:, suggested:)
      amount, minimum, suggested = [amount, minimum, suggested].map { it unless it.to_i.zero? }
      case pricing
      when "FIXED"
        raise InvalidRequest, "minimum and suggested are only for open pricing" if minimum || suggested

        within!("amount", amount, MIN_AMOUNT, MAX_AMOUNT)
        { pricing:, amount:, min_amount: nil, suggested_amount: nil }
      when "OPEN"
        raise InvalidRequest, "amount is only for fixed pricing; use minimum and suggested" if amount

        minimum ||= MIN_AMOUNT
        within!("minimum", minimum, MIN_AMOUNT, MAX_CHOSEN_AMOUNT)
        within!("suggested", suggested, minimum, MAX_CHOSEN_AMOUNT) if suggested
        { pricing:, amount: nil, min_amount: minimum, suggested_amount: suggested }
      else raise InvalidRequest, "pricing must be fixed or open"
      end
    end

    def check_payment!(link, amount)
      if link[:pricing] == "FIXED"
        raise InvalidRequest, "amount must be #{link[:amount]}, the link's price" unless amount == link[:amount]
      else
        within!("amount", amount, link[:min_amount], MAX_CHOSEN_AMOUNT)
      end
    end

    def within!(name, value, least, most)
      return if value.is_a?(Integer) && value.between?(least, most)

      raise InvalidRequest, "#{name} must be between #{least} and #{most}"
    end
    private_class_method :within!
  end
end
