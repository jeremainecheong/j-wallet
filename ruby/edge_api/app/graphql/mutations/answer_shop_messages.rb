# frozen_string_literal: true

module Mutations
  # The link at the end of a shop's message. It works without signing in,
  # because the way out must never be harder than the way in; all it can do is
  # stop that shop's messages to one person, or undo that.
  class AnswerShopMessages < BaseMutation
    description "Stop a shop's messages from the link in one, or start them again"

    argument :code, String, required: true
    argument :messages, Boolean, required: true

    field :merchant_name, String
    field :messages, Boolean
    field :errors, [Types::UserErrorType], null: false

    def resolve(code:, messages:)
      return { errors: [user_error("RATE_LIMITED", "Too many tries. Wait a few minutes.")] } unless within_limit?(:stop_code)

      shop = core.customers.answer_by_stop_code(Jwallet::Core::V1::AnswerByStopCodeRequest.new(code:, messages:),
                                                deadline: core_deadline)
      { merchant_name: shop.merchant_name, messages: shop.messages, errors: [] }
    rescue GRPC::NotFound, GRPC::InvalidArgument
      { errors: [user_error("NOT_FOUND", "This link does not belong to a shop's messages.")] }
    rescue GRPC::Unavailable, GRPC::DeadlineExceeded, GRPC::Aborted
      { errors: [user_error("RETRY", "Could not save that. Try again.")] }
    end
  end
end
