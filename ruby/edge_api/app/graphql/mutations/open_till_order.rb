# frozen_string_literal: true

module Mutations
  # The customer at the counter pressed Pay: makes the order for the sale they
  # scanned, with their tip in it, to be paid like any other.
  class OpenTillOrder < BaseMutation
    V1 = Jwallet::Core::V1

    description "Create the order for a sale at the counter. Asking again with the same total returns the same order."

    argument :code, String, required: true
    argument :tip_minor, GraphQL::Types::BigInt, required: true, description: "0 when there is none"
    argument :total_minor, GraphQL::Types::BigInt, required: true, description: "What the page showed: the sale and the tip"

    field :order, Types::OrderType
    field :errors, [Types::UserErrorType], null: false

    CLOSED = {
      "till_sale_paid" => "This is already paid. You were not charged again.",
      "till_sale_paying" => "A payment for this is already going through.",
      "till_sale_cancelled" => "The shop cancelled this sale. You were not charged.",
      "till_sale_expired" => "This ran out of time. Ask the shop for a new code. You were not charged."
    }.freeze
    AMOUNTS = (0..((2**63) - 1))

    def resolve(code:, tip_minor:, total_minor:)
      return failure(:INVALID, "Enter an amount") unless AMOUNTS.cover?(tip_minor) && AMOUNTS.cover?(total_minor)
      return failure(:RATE_LIMITED, "Too many tries. Wait a few minutes.") unless within_limit?(:till_order)

      request = V1::OpenTillOrderRequest.new(code:, tip_minor:, total_minor:)
      { order: core.till.open_till_order(request, deadline: core_deadline).order, errors: [] }
    rescue GRPC::NotFound
      failure(:NOT_FOUND, "There is no sale at this address.")
    rescue GRPC::InvalidArgument
      failure(:INVALID, "That tip is not accepted here. Choose another.")
    rescue GRPC::FailedPrecondition => e
      failure(:NOT_PAYABLE, CLOSED.fetch(e.metadata["error-code"], "The shop is not taking payments at the moment."))
    rescue GRPC::Aborted, GRPC::Unavailable, GRPC::DeadlineExceeded
      failure(:RETRY, "We could not reach the shop. Try again; you will not be charged twice.")
    end

    private

    def failure(code, message) = { order: nil, errors: [user_error(code.to_s, message)] }
  end
end
