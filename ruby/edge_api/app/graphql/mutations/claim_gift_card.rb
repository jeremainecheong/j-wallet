# frozen_string_literal: true

module Mutations
  # Saves a gift card to the buyer's wallet. From then on nobody else can use it.
  class ClaimGiftCard < BaseMutation
    include GiftCardAnswers

    description "Save a gift card to the buyer's wallet"

    argument :code, String, required: true

    field :gift_card, Types::GiftCardType
    field :errors, [Types::UserErrorType], null: false

    def resolve(code:)
      buyer_id = buyer_id!
      return failure(:RATE_LIMITED, "Too many tries. Wait a few minutes.") unless within_limit?(:checkout_code)

      request = Jwallet::Core::V1::ClaimGiftCardRequest.new(code:, buyer_id:)
      { gift_card: core.gift_cards.claim_gift_card(request, deadline: core_deadline), errors: [] }
    rescue GRPC::NotFound, GRPC::InvalidArgument
      failure(:NOT_FOUND, "There is no gift card with this code.")
    rescue GRPC::FailedPrecondition => e
      failure(:CODE_REFUSED, WORDS.fetch(e.metadata.to_h["error-code"], "This gift card cannot be saved."))
    rescue GRPC::Aborted, GRPC::Unavailable, GRPC::DeadlineExceeded
      failure(:RETRY, "We could not save it. Try again.")
    end

    private

    def failure(code, message) = { gift_card: nil, errors: [user_error(code.to_s, message)] }
  end
end
