# frozen_string_literal: true

module Mutations
  # Shared by the subscription mutations: calling core, starting the card
  # payment it asks for, and passing its refusals on as user errors.
  class SubscriptionMutation < BaseMutation
    V1 = Jwallet::Core::V1

    field :subscription, Types::SubscriptionType
    field :errors, [Types::UserErrorType], null: false

    private

    def service = core.subscriptions

    # Yields for core's answer; a refusal answers with errors only.
    def answering
      { subscription: yield.subscription, errors: [] }
    rescue GRPC::BadStatus => e
      refused(e)
    end

    # The same for what may need a card payment. Repeating it with the same key
    # starts the workflow again if the first start was lost.
    def paying(idempotency_key)
      return refused_with(:INVALID, "idempotency_key must be 1 to 255 characters") unless idempotency_key.length.between?(1, 255)

      done = yield V1::IdempotencyContext.new(actor: "buyer:#{buyer_id!}", key: idempotency_key)
      context.fetch(:workflows).start(done.attempt) if done.attempt
      { subscription: done.subscription, payment_attempt: done.attempt, errors: [] }
    rescue GRPC::BadStatus, Temporalio::Error => e
      refused(e)
    end

    def refused(error) = refused_with(*Subscriptions.refusal(error))
    def refused_with(code, message) = { subscription: nil, payment_attempt: nil, errors: [user_error(code.to_s, message)] }
  end
end
