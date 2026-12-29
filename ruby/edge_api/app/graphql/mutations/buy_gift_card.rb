# frozen_string_literal: true

module Mutations
  # Somebody decides to buy a gift card: makes the order that sells it, which is
  # then paid like any other. No account is needed.
  class BuyGiftCard < BaseMutation
    V1 = Jwallet::Core::V1

    description "Create the order for a gift card somebody is about to pay"

    argument :shop_code, String, required: true
    argument :amount_minor, GraphQL::Types::BigInt, required: true
    argument :from_name, String, required: false, default_value: ""
    argument :to_name, String, required: false, default_value: ""
    argument :message, String, required: false, default_value: ""
    argument :to_email, String, required: false, default_value: "", description: "Where to send it once it is paid"
    argument :idempotency_key, String, required: true, description: "One per purchase; reuse it when retrying"

    field :order, Types::OrderType
    field :token, String, description: "Pass to Query.boughtGiftCard to see the card after paying"
    field :errors, [Types::UserErrorType], null: false

    # What core says about words it does not take, and what to tell the buyer.
    WORDS = {
      "web address" => "Leave web addresses out of the names and the message.",
      "email address" => "Check the email address.",
      "characters" => "That is too long. Make it a little shorter.",
      "is worth" => "Choose an amount between $5 and $500."
    }.freeze

    def resolve(shop_code:, amount_minor:, idempotency_key:, **words)
      return failure(:INVALID, "idempotency_key must be 1 to 255 characters") unless idempotency_key.length.between?(1, 255)
      return failure(:RATE_LIMITED, "Too many gift cards at once. Wait a few minutes.") unless within_limit?(:gift_card)

      if SharedDemo.on?
        return failure(:INVALID, "The shared demo sends no emails. Share the card yourself instead.") if words[:to_email].present?

        words = words.merge(to_name: "", **SharedDemo::GIFT_WORDS)
      end
      order = buy(shop_code, amount_minor, idempotency_key, words)
      { order:, token: context.fetch(:gift_tokens).issue(order.id), errors: [] }
    rescue GRPC::BadStatus => e
      refused(e)
    end

    private

    def buy(shop_code, amount_minor, key, words)
      buyer_id = context[:buyer_id].to_s
      actor = buyer_id.empty? ? "guest:gift:#{shop_code}" : "buyer:#{buyer_id}"
      idempotency = V1::IdempotencyContext.new(actor:, key:)
      request = V1::BuyGiftCardRequest.new(idempotency:, shop_code:, amount_minor:, buyer_id:, **words)
      core.gift_cards.buy_gift_card(request, deadline: core_deadline).order
    end

    def refused(error)
      case error
      when GRPC::NotFound then failure(:NOT_FOUND, "This shop has stopped selling gift cards. You were not charged.")
      when GRPC::InvalidArgument
        failure(:INVALID, WORDS.find { |part, _| error.details.include?(part) }&.last || "Reload the page and try again.")
      when GRPC::FailedPrecondition then failure(:NOT_PAYABLE, "The shop is not taking payments here at the moment.")
      when GRPC::Aborted, GRPC::Unavailable, GRPC::DeadlineExceeded
        failure(:RETRY, "We could not reach the shop. Try again; you will not be charged twice.")
      else raise error
      end
    end

    def failure(code, message) = { order: nil, token: nil, errors: [user_error(code.to_s, message)] }
  end
end
