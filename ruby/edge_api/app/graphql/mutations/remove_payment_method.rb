# frozen_string_literal: true

module Mutations
  # Removes a saved card from the account and detaches it in Stripe.
  class RemovePaymentMethod < CardMutation
    description "Remove a saved card"

    def resolve(id:)
      guarded do
        card = core.buyers.remove_saved_payment_method(ref(id), deadline: core_deadline).payment_method
        begin
          context.fetch(:saved_cards).remove(saved_card_id: card.id, payment_method_id: card.stripe_payment_method_id)
        rescue Temporalio::Error => e
          # Core has removed it, so it is never offered again; the Stripe
          # detach is housekeeping.
          Rails.logger.warn("card #{card.id} removed but not detached: #{e.message}")
        end
      end
    end
  end
end
