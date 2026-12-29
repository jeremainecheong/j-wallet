# frozen_string_literal: true

module Mutations
  # A buyer decides to buy a prepaid deal: makes the order that sells it, which
  # is then paid like any other. What they bought is theirs once it is.
  class BuyDeal < BaseMutation
    V1 = Jwallet::Core::V1

    description "Create the order for a prepaid deal the buyer is about to pay"

    argument :deal_id, ID, required: true
    argument :idempotency_key, String, required: true, description: "One per purchase; reuse it when retrying"

    field :order, Types::OrderType
    field :errors, [Types::UserErrorType], null: false

    REFUSALS = {
      "deal_gone" => [:SOLD_OUT, "The shop has stopped selling this. You were not charged."],
      "deal_too_much_held" => [:LIMIT_EXCEEDED, "You already have plenty to spend here. Use some of it first."]
    }.freeze
    CLOSED = [:NOT_PAYABLE, "The shop is not taking payments here at the moment."].freeze

    def resolve(deal_id:, idempotency_key:)
      buyer_id = buyer_id!
      return failure(:INVALID, "idempotency_key must be 1 to 255 characters") unless idempotency_key.length.between?(1, 255)

      idempotency = V1::IdempotencyContext.new(actor: "buyer:#{buyer_id}", key: idempotency_key)
      request = V1::BuyDealRequest.new(idempotency:, deal_id:, buyer_id:)
      { order: core.deals.buy_deal(request, deadline: core_deadline).order, errors: [] }
    rescue GRPC::BadStatus => e
      refused(e)
    end

    private

    def refused(error)
      case error
      when GRPC::NotFound then failure(*REFUSALS.fetch("deal_gone"))
      when GRPC::InvalidArgument then failure(:INVALID, "That did not go through. Reload the page and try again.")
      when GRPC::FailedPrecondition
        failure(*REFUSALS.fetch(error.metadata.to_h["error-code"], CLOSED))
      when GRPC::Aborted, GRPC::Unavailable, GRPC::DeadlineExceeded
        failure(:RETRY, "We could not reach the shop. Try again; you will not be charged twice.")
      else raise error
      end
    end

    def failure(code, message) = { order: nil, errors: [user_error(code.to_s, message)] }
  end
end
