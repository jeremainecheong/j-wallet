# frozen_string_literal: true

module Mutations
  # Takes the gift cards somebody without an account put on an unpaid order off again.
  class RemoveGiftCards < CodeMutation
    description "Take gift cards off an unpaid order"

    argument :order_id, ID, required: true

    def resolve(order_id:)
      core_answer { core.gift_cards.remove_gift_cards(V1::RemoveGiftCardsRequest.new(order_id:), deadline: core_deadline) }
    end
  end
end
