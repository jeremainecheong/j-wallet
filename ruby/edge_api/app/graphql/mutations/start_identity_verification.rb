# frozen_string_literal: true

module Mutations
  # Starts (or resumes) the signed-in buyer's identity check with Stripe
  # Identity and returns the hosted page to send them to. Needs a profile.
  # When the buyer returns, poll Buyer.identity: the tier changes once Stripe
  # reports the outcome.
  class StartIdentityVerification < BaseMutation
    description "Start or resume the signed-in buyer's identity check; returns Stripe Identity's hosted page"

    argument :idempotency_key, String, required: true

    field :url, String, description: "Stripe Identity's hosted page; null when the check needs nothing from the buyer"
    field :identity, Types::BuyerIdentityType
    field :errors, [Types::UserErrorType], null: false

    def resolve(idempotency_key:)
      buyer_id = buyer_id!
      return failure(:INVALID, "idempotency_key must be 1 to 255 characters") unless idempotency_key.length.between?(1, 255)

      check = core.identity.start_verification(
        Jwallet::Core::V1::StartVerificationRequest.new(
          idempotency: Jwallet::Core::V1::IdempotencyContext.new(actor: "buyer:#{buyer_id}", key: idempotency_key), buyer_id:
        ), deadline: core_deadline
      )
      link = context.fetch(:identity_checks).link(check.check_id)
      { url: link["url"], identity: Kyc.find(core, buyer_id:, deadline: core_deadline), errors: [] }
    rescue GRPC::FailedPrecondition, GRPC::InvalidArgument => e
      failure(:INVALID, e.details)
    rescue GRPC::Aborted, GRPC::Unavailable, GRPC::DeadlineExceeded, Temporalio::Error
      failure(:RETRY, "We could not start the check. Try again.")
    end

    private

    def failure(code, message) = { url: nil, identity: nil, errors: [user_error(code.to_s, message)] }
  end
end
