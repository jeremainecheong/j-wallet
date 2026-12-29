# frozen_string_literal: true

module Mutations
  # The buyer uses one of what their plan includes, at the counter.
  class UseSubscription < SubscriptionMutation
    description "Use one of what the plan includes, such as today's coffee. The shop sees it at once"

    argument :id, ID, required: true
    argument :idempotency_key, String, required: true, description: "One per use; reuse it when retrying"

    field :use, Types::SubscriptionUseType

    def resolve(id:, idempotency_key:)
      return refused_with(:INVALID, "idempotency_key must be 1 to 255 characters") unless idempotency_key.length.between?(1, 255)

      buyer_id = buyer_id!
      idempotency = V1::IdempotencyContext.new(actor: "buyer:#{buyer_id}", key: idempotency_key)
      done = service.use_subscription(V1::UseSubscriptionRequest.new(idempotency:, id:, buyer_id:), deadline: core_deadline)
      { subscription: done.subscription, use: done.use, errors: [] }
    rescue GRPC::BadStatus => e
      refused(e)
    end
  end
end
