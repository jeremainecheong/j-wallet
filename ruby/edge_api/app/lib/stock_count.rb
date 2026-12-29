# frozen_string_literal: true

# {count, seen} as core takes it. Raises when they are not whole numbers.
module StockCount
  MAX = 1_000_000

  module_function

  def from(given)
    given = {} unless given.respond_to?(:key?) # null: stop counting
    Jwallet::Core::V1::StockCount.new(**{ count: number(given[:count]), seen: number(given[:seen]) }.compact)
  end

  def number(value)
    return if value.nil?
    return value if value.is_a?(Integer) && value.between?(0, MAX)

    raise ApiErrors::ApiError.new(status: 400, type: "invalid_request_error", code: "parameter_invalid", param: "stock",
                                  message: "stock must be a number from 0 to #{MAX}")
  end
  private_class_method :number
end
