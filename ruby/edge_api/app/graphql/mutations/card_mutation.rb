# frozen_string_literal: true

module Mutations
  # Changes one of the buyer's saved cards and returns the updated list.
  class CardMutation < BaseMutation
    argument :id, ID, required: true, description: "A SavedPaymentMethod id"

    field :payment_methods, [Types::SavedPaymentMethodType], null: false
    field :errors, [Types::UserErrorType], null: false

    private

    def ref(id) = Jwallet::Core::V1::SavedPaymentMethodRef.new(buyer_id: buyer_id!, saved_payment_method_id: id)

    def updated(errors = [])
      { payment_methods: SavedCards.list(core, buyer_id: buyer_id!, deadline: core_deadline), errors: }
    end

    def guarded
      yield
      updated
    rescue GRPC::NotFound, GRPC::InvalidArgument
      updated([user_error("NOT_FOUND", "That card is not on your account.")])
    end
  end
end
