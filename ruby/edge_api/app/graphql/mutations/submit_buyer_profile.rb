# frozen_string_literal: true

module Mutations
  # The buyer adds or corrects their name and country. A profile moves an
  # UNVERIFIED buyer to BASIC; changing a verified name or country means
  # verifying again.
  class SubmitBuyerProfile < BaseMutation
    description "Add or correct the signed-in buyer's name and country"

    argument :first_name, String, required: true
    argument :last_name, String, required: true
    argument :country, String, required: true, description: "ISO 3166-1 alpha-2, e.g. US"
    argument :idempotency_key, String, required: true

    field :identity, Types::BuyerIdentityType
    field :errors, [Types::UserErrorType], null: false

    def resolve(first_name:, last_name:, country:, idempotency_key:)
      buyer_id = buyer_id!
      return failure(:INVALID, "idempotency_key must be 1 to 255 characters") unless idempotency_key.length.between?(1, 255)

      request = Jwallet::Core::V1::SubmitBuyerProfileRequest.new(
        idempotency: Jwallet::Core::V1::IdempotencyContext.new(actor: "buyer:#{buyer_id}", key: idempotency_key),
        buyer_id:, first_name:, last_name:, country:
      )
      { identity: core.identity.submit_buyer_profile(request, deadline: core_deadline), errors: [] }
    rescue GRPC::InvalidArgument => e
      failure(:INVALID, e.details)
    rescue GRPC::Aborted, GRPC::Unavailable, GRPC::DeadlineExceeded
      failure(:RETRY, "We could not save your details. Try again.")
    end

    private

    def failure(code, message) = { identity: nil, errors: [user_error(code.to_s, message)] }
  end
end
