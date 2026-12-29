# frozen_string_literal: true

module Mutations
  # Puts a discount code on an order before it is paid.
  class ApplyCode < CodeMutation
    MAX_LENGTH = 40

    description "Use a discount code on an unpaid order, in place of any it has"

    argument :order_id, ID, required: true
    argument :code, String, required: true

    def resolve(order_id:, code:)
      return failure(:CODE_REFUSED, WORDS.fetch("discount_unknown")) unless code.strip.length.between?(1, MAX_LENGTH)
      return failure(:RATE_LIMITED, "Too many tries. Wait a few minutes.") unless within_limit?(:checkout_code)

      core_answer do
        request = V1::ApplyDiscountRequest.new(order_id:, code:, buyer_id: context[:buyer_id].to_s)
        core.discounts.apply_discount(request, deadline: core_deadline)
      end
    end
  end
end
