# frozen_string_literal: true

module Mutations
  # Saves a card to the signed-in buyer's account (their Stripe Customer), so
  # checkout can offer it next time without typing it again. Needs an account
  # (email sign-in); sandbox guests get NOT_ALLOWED.
  class SavePaymentMethod < BaseMutation
    description "Save a card for later"

    argument :stripe_payment_method_id, String,
             required: true, description: "A PaymentMethod from Stripe.js, or a Stripe test id such as pm_card_visa"
    argument :idempotency_key, String, required: true, description: "One per card being saved; reuse it to retry"

    field :payment_method, Types::SavedPaymentMethodType
    field :errors, [Types::UserErrorType], null: false

    def resolve(stripe_payment_method_id:, idempotency_key:)
      buyer_id = buyer_id!
      unless idempotency_key.match?(/\A[\w-]{1,64}\z/)
        return failure(:INVALID,
                       "idempotency_key must be 1 to 64 letters, digits or dashes")
      end
      return failure(:INVALID, "stripePaymentMethodId must start with pm_") unless stripe_payment_method_id.start_with?("pm_")

      card = context.fetch(:saved_cards).save(buyer_id:, payment_method_id: stripe_payment_method_id, key: idempotency_key)
      { payment_method: card.transform_keys(&:to_sym), errors: [] }
    rescue SavedCardWorkflows::CardRefused => e
      failure(:CARD_DECLINED, e.message)
    rescue SavedCardWorkflows::StillSaving, Temporalio::Error
      failure(:RETRY, "We could not finish saving the card. Try again; it will not be saved twice.")
    rescue GRPC::NotFound
      failure(:NOT_ALLOWED, "Sign in with your email to save cards.")
    end

    private

    def failure(code, message) = { payment_method: nil, errors: [user_error(code.to_s, message)] }
  end
end
