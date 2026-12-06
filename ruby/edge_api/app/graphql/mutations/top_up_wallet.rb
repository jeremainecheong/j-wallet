# frozen_string_literal: true

module Mutations
  # The buyer adds money to their J-Wallet by card. Core records the top-up
  # and its card attempt; PaymentWorkflow charges the card, and the wallet is
  # credited only when Stripe reports the charge captured. Poll
  # Query.topup (or the returned paymentAttempt) for the outcome.
  class TopUpWallet < BaseMutation
    description "Add money to the signed-in buyer's wallet by card"

    argument :amount_minor, GraphQL::Types::BigInt, required: true, description: "In minor units, at most 1,000,000"
    argument :currency, String, required: false, default_value: "USD"
    argument :stripe_payment_method_id, String,
             required: true,
             description: "A PaymentMethod from Stripe.js, or a Stripe test id such as pm_card_visa"
    argument :idempotency_key, String,
             required: true,
             description: "One per top-up; reuse it when retrying a top-up whose outcome is unknown"

    field :topup, Types::TopupType
    field :payment_attempt, Types::PaymentAttemptType
    field :errors, [Types::UserErrorType], null: false

    def resolve(amount_minor:, currency:, stripe_payment_method_id:, idempotency_key:)
      buyer_id = buyer_id!
      return failure(:INVALID, "idempotency_key must be 1 to 255 characters") unless idempotency_key.length.between?(1, 255)
      return failure(:INVALID, "stripePaymentMethodId is required") if stripe_payment_method_id.empty?

      currency = currency.upcase
      wallet_id = Checkout.wallet_id(core, buyer_id:, currency:, deadline: core_deadline)
      started = core.funding.start_topup(
        Jwallet::Core::V1::StartTopupRequest.new(
          idempotency: Jwallet::Core::V1::IdempotencyContext.new(actor: "buyer:#{buyer_id}", key: idempotency_key),
          wallet_id:, amount: Jwallet::Core::V1::Money.new(amount_minor:, currency:), stripe_payment_method_id:
        ), deadline: core_deadline
      )
      context.fetch(:workflows).start(started.card_attempt)
      attempt = Checkout.find_attempt(core, started.card_attempt.attempt_id, deadline: core_deadline)
      { topup: started.topup, payment_attempt: attempt, errors: [] }
    rescue GRPC::InvalidArgument => e
      failure(:INVALID, e.details)
    rescue GRPC::FailedPrecondition => e
      kyc = Kyc.refusal(e) or raise
      failure(*kyc)
    rescue GRPC::Aborted, GRPC::Unavailable, GRPC::DeadlineExceeded, Temporalio::Error
      failure(:RETRY, "We could not start the top-up. Try again with the same key; you will not be charged twice.")
    end

    private

    def failure(code, message) = { topup: nil, payment_attempt: nil, errors: [user_error(code.to_s, message)] }
  end
end
