# frozen_string_literal: true

module Mutations
  # Takes the discount code off an unpaid order.
  class RemoveCode < CodeMutation
    description "Take the discount code off an unpaid order"

    argument :order_id, ID, required: true

    def resolve(order_id:)
      core_answer { core.discounts.remove_discount(V1::RemoveDiscountRequest.new(order_id:), deadline: core_deadline) }
    end
  end
end
