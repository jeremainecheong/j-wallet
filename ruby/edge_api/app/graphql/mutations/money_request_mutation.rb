# frozen_string_literal: true

module Mutations
  # Shared by the money request mutations: calling core and passing its
  # refusals on as user errors.
  class MoneyRequestMutation < BaseMutation
    field :errors, [Types::UserErrorType], null: false

    private

    def requests = core.money_requests

    # Yields for the payload; a refusal answers with errors only.
    def answering
      { errors: [], **yield }
    rescue Wallets::Invalid => e
      { errors: [user_error("INVALID", e.message)] }
    rescue GRPC::BadStatus => e
      code, message = MoneyRequests.refusal(e)
      { errors: [user_error(code.to_s, message)] }
    end

    def idempotency(buyer_id, key)
      raise Wallets::Invalid, "idempotency_key must be 1 to 255 characters" unless key.length.between?(1, 255)

      Jwallet::Core::V1::IdempotencyContext.new(actor: "buyer:#{buyer_id}", key:)
    end
  end
end
