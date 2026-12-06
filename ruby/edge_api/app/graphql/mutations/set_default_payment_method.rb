# frozen_string_literal: true

module Mutations
  # Makes a saved card the one checkout offers first.
  class SetDefaultPaymentMethod < CardMutation
    description "Offer this card first at checkout"

    def resolve(id:)
      guarded { core.buyers.set_default_payment_method(ref(id), deadline: core_deadline) }
    end
  end
end
