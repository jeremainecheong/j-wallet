# frozen_string_literal: true

module Mutations
  # What putting a code on an order and taking it off have in common. The order
  # id is what allows it, as with orderPreview.
  class CodeMutation < BaseMutation
    V1 = Jwallet::Core::V1

    WORDS = {
      "discount_unknown" => "That code does not work here. Check it and try again.",
      "discount_expired" => "That code has expired.",
      "discount_used_up" => "That code has been used up.",
      "discount_min_spend" => "This order is too small for that code.",
      "discount_too_small" => "This order is too small for that code.",
      "discount_sign_in" => "That code works once per customer. Sign in to use it.",
      "discount_already_used" => "You have already used that code.",
      **GiftCardAnswers::WORDS
    }.freeze

    field :order, Types::OrderType
    field :errors, [Types::UserErrorType], null: false

    private

    def core_answer
      { order: yield.order, errors: [] }
    rescue GRPC::FailedPrecondition => e
      words = WORDS[e.metadata.to_h["error-code"]]
      words ? failure(:CODE_REFUSED, words) : failure(:NOT_PAYABLE, "This order can no longer be changed.")
    rescue GRPC::NotFound, GRPC::InvalidArgument
      failure(:NOT_FOUND, "Order not found")
    rescue GRPC::Aborted, GRPC::Unavailable, GRPC::DeadlineExceeded
      failure(:RETRY, "We could not reach the shop. Try again.")
    end

    def failure(code, message) = { order: nil, errors: [user_error(code.to_s, message)] }
  end
end
