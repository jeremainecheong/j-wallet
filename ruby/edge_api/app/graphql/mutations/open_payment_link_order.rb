# frozen_string_literal: true

module Mutations
  # Someone looking at a payment link decided to pay: makes their order, which
  # is then paid like any other. Pages call it when Pay is pressed, not when
  # they open, so shops do not collect orders nobody meant to place.
  class OpenPaymentLinkOrder < BaseMutation
    V1 = Jwallet::Core::V1

    description "Create the order for a payment link the buyer is about to pay"

    argument :code, String, required: true
    argument :amount_minor, GraphQL::Types::BigInt,
             required: true, description: "The link's price, or what the buyer chose when the price is open"
    argument :idempotency_key, String, required: true, description: "One per purchase; reuse it when retrying"

    field :order, Types::OrderType
    field :errors, [Types::UserErrorType], null: false

    INT64_MAX = (2**63) - 1

    def resolve(code:, amount_minor:, idempotency_key:)
      return failure(:INVALID, "idempotency_key must be 1 to 255 characters") unless idempotency_key.length.between?(1, 255)
      return failure(:INVALID, "Enter an amount") unless amount_minor.between?(1, INT64_MAX)
      return failure(:RATE_LIMITED, "Too many tries. Wait a few minutes.") unless within_limit?(:payment_link_order)

      idempotency = V1::IdempotencyContext.new(actor: "payment_link:#{code.downcase}", key: idempotency_key)
      request = V1::OpenPaymentLinkOrderRequest.new(idempotency:, code:, amount_minor:)
      { order: core.payment_links.open_payment_link_order(request, deadline: core_deadline).order, errors: [] }
    rescue GRPC::BadStatus => e
      refused(e)
    end

    private

    def refused(error)
      case error
      when GRPC::NotFound then failure(:NOT_FOUND, "There is nothing for sale at this address.")
      when GRPC::InvalidArgument then failure(:INVALID, "That amount is not accepted here. Reload the page and try again.")
      when GRPC::FailedPrecondition
        return failure(:SOLD_OUT, "This just sold out. You were not charged.") if error.metadata["error-code"] == "sold_out"

        failure(:NOT_PAYABLE, "The shop is not taking payments here at the moment.")
      when GRPC::Aborted, GRPC::Unavailable, GRPC::DeadlineExceeded
        failure(:RETRY, "We could not reach the shop. Try again; you will not be charged twice.")
      else raise error
      end
    end

    def failure(code, message) = { order: nil, errors: [user_error(code.to_s, message)] }
  end
end
