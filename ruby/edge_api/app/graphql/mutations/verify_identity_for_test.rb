# frozen_string_literal: true

module Mutations
  # Sandbox only: passes a simulated identity check for the signed-in buyer,
  # without Stripe. Core refuses unless JWALLET_ALLOW_TEST_VERIFICATION=1.
  class VerifyIdentityForTest < BaseMutation
    description "Sandbox only: verify the signed-in buyer with a simulated identity check"

    argument :idempotency_key, String, required: true

    field :identity, Types::BuyerIdentityType
    field :errors, [Types::UserErrorType], null: false

    def resolve(idempotency_key:)
      buyer_id = buyer_id!
      return failure(:INVALID, "idempotency_key must be 1 to 255 characters") unless idempotency_key.length.between?(1, 255)

      request = Jwallet::Core::V1::VerifyBuyerForTestRequest.new(
        idempotency: Jwallet::Core::V1::IdempotencyContext.new(actor: "buyer:#{buyer_id}", key: idempotency_key), buyer_id:
      )
      { identity: core.identity.verify_buyer_for_test(request, deadline: core_deadline), errors: [] }
    rescue GRPC::PermissionDenied
      failure(:NOT_ALLOWED, "Simulated verification is turned off on this server")
    rescue GRPC::InvalidArgument, GRPC::FailedPrecondition => e
      failure(:INVALID, e.details)
    rescue GRPC::Aborted, GRPC::Unavailable, GRPC::DeadlineExceeded
      failure(:RETRY, "We could not confirm this. Try again; it will not happen twice.")
    end

    private

    def failure(code, message) = { identity: nil, errors: [user_error(code.to_s, message)] }
  end
end
