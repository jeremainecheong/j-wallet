# frozen_string_literal: true

module Mutations
  # The customer changed their mind before the shop started. Whoever has the
  # order's address may cancel; the money goes back to whoever paid.
  class CancelStoreOrder < BaseMutation
    V1 = Jwallet::Core::V1

    description "Cancel an order placed ahead and get the money back, until the shop starts on it"

    argument :code, String, required: true
    argument :idempotency_key, String, required: true, description: "One per attempt; reuse it when retrying"

    field :store_order, Types::StoreOrderType
    field :errors, [Types::UserErrorType], null: false

    REFUSALS = {
      "store_order_started" => "The shop has already started on it. Ask them if they can still stop.",
      "store_order_collected" => "This order was already picked up.",
      "store_order_unpaid" => "This order is not paid, so there is nothing to cancel."
    }.freeze

    def resolve(code:, idempotency_key:)
      return failure(:INVALID, "idempotency_key must be 1 to 255 characters") unless idempotency_key.length.between?(1, 255)
      return failure(:RATE_LIMITED, "Too many tries. Wait a few minutes.") unless within_limit?(:store_order)

      idempotency = V1::IdempotencyContext.new(actor: "store_order:#{code.downcase}", key: idempotency_key)
      StoreCancellation.call(core, V1::CancelStoreOrderRequest.new(idempotency:, code:), deadline: core_deadline)
      { store_order: core.store.resolve_store_order(V1::ResolveStoreOrderRequest.new(code:), deadline: core_deadline),
        errors: [] }
    rescue GRPC::NotFound
      failure(:NOT_FOUND, "There is no order at this address.")
    rescue GRPC::FailedPrecondition => e
      failure(:NOT_PAYABLE, REFUSALS.fetch(e.metadata["error-code"], "This order cannot be cancelled here. Ask the shop."))
    rescue GRPC::Aborted, GRPC::Unavailable, GRPC::DeadlineExceeded, Temporalio::Error::RPCError
      failure(:RETRY, "We could not confirm this. Try again; it will not be refunded twice.")
    end

    private

    def failure(code, message) = { store_order: nil, errors: [user_error(code.to_s, message)] }
  end
end
