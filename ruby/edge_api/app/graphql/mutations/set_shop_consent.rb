# frozen_string_literal: true

module Mutations
  # The buyer decides what a shop may see and whether it may write to them.
  class SetShopConsent < BaseMutation
    V1 = Jwallet::Core::V1

    description "Share your first name and email with a shop, let it write to you, or stop either"

    argument :merchant_id, ID, required: false, description: "This or orderId"
    argument :order_id, ID, required: false, description: "An order the buyer paid at the shop"
    argument :shared, Boolean, required: true
    argument :messages, Boolean, required: true, description: "Only together with shared"

    field :shop, Types::ShopConsentType
    field :errors, [Types::UserErrorType], null: false

    def resolve(shared:, messages:, merchant_id: "", order_id: "")
      source = order_id.present? ? "PAID" : "WALLET"
      request = V1::SetShopConsentRequest.new(buyer_id: buyer_id!, merchant_id:, order_id:, shared:, messages:, source:)
      { shop: core.customers.set_shop_consent(request, deadline: core_deadline), errors: [] }
    rescue GRPC::NotFound
      { errors: [user_error("NOT_FOUND", "We could not find that shop.")] }
    rescue GRPC::InvalidArgument
      { errors: [user_error("INVALID", "Sign in with your email first. Guests have nothing to share.")] }
    rescue GRPC::Unavailable, GRPC::DeadlineExceeded, GRPC::Aborted
      { errors: [user_error("RETRY", "Could not save that. Try again.")] }
    end
  end
end
