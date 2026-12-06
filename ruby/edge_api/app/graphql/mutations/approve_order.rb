# frozen_string_literal: true

module Mutations
  # The buyer approves an order with a funding source.
  #
  # WALLET pays a CAPTURE order in full in one core transaction (PayWithWallet).
  # CARD asks core to start a card payment attempt (the order becomes APPROVED)
  # and starts PaymentWorkflow for it; the payload returns the attempt, which
  # the client polls with Query.paymentAttempt.
  #
  # Retrying with the same idempotency key never pays twice: core claims
  # (actor, operation, key) in the same transaction as the effect, and the
  # workflow id is derived from the attempt.
  class ApproveOrder < BaseMutation
    description "Pay an order as the signed-in buyer"

    argument :order_id, ID, required: true
    argument :funding_kind, Types::FundingKindEnum, required: true
    argument :idempotency_key, String,
             required: true,
             description: "One per checkout attempt; reuse it when retrying an attempt whose outcome is unknown"
    argument :stripe_payment_method_id, String,
             required: false,
             description: "For CARD: a PaymentMethod from Stripe.js, or a Stripe test id such as pm_card_visa"

    field :order, Types::OrderType
    field :payment, Types::PaymentType, description: "Set when the money moved at once (WALLET)"
    field :payment_attempt, Types::PaymentAttemptType, description: "Set for CARD; poll it for the outcome"
    field :errors, [Types::UserErrorType], null: false

    def resolve(order_id:, funding_kind:, idempotency_key:, stripe_payment_method_id: nil)
      buyer_id = buyer_id!
      return failure(:INVALID, "idempotency_key must be 1 to 255 characters") unless idempotency_key.length.between?(1, 255)

      order = Checkout.find_order(core, order_id, deadline: core_deadline)
      return failure(:NOT_FOUND, "Order not found") unless order

      @actor = "buyer:#{buyer_id}"
      @key = idempotency_key
      funding_kind == "CARD" ? pay_with_card(order, stripe_payment_method_id.to_s) : pay_with_wallet(buyer_id, order)
    end

    private

    def idempotency = Jwallet::Core::V1::IdempotencyContext.new(actor: @actor, key: @key)

    def pay_with_wallet(buyer_id, order)
      wallet_id = Checkout.wallet_id(core, buyer_id:, currency: order.amount.currency, deadline: core_deadline)
      request = Jwallet::Core::V1::PayWithWalletRequest.new(idempotency:, order_id: order.id, wallet_id:)
      response = core.orders.pay_with_wallet(request, deadline: core_deadline)
      payment = { id: response.payment_id, funding_kind: "WALLET", amount: response.order.amount }
      { order: response.order, payment:, payment_attempt: nil, errors: [] }
    rescue GRPC::BadStatus => e
      core_refusal(e, order)
    end

    def pay_with_card(order, payment_method_id)
      return failure(:INVALID, "stripePaymentMethodId is required for CARD", order) if payment_method_id.empty?

      request = Jwallet::Core::V1::StartCardPaymentRequest.new(idempotency:, order_id: order.id,
                                                               stripe_payment_method_id: payment_method_id)
      attempt = core.card_payments.start_card_payment(request, deadline: core_deadline).attempt
      context.fetch(:workflows).start(attempt)
      current = Checkout.find_order(core, order.id, deadline: core_deadline) || order
      { order: current, payment: nil, payment_attempt: attempt, errors: [] }
    rescue GRPC::BadStatus => e
      core_refusal(e, order)
    rescue Temporalio::Error
      # The attempt is committed but its workflow did not start. Retrying with
      # the same key returns the same attempt and starts the workflow.
      failure(:RETRY, "We could not start the card payment. Try again; you will not be charged twice.", order)
    end

    def core_refusal(error, order)
      case error
      when GRPC::FailedPrecondition then refused(error, order)
      when GRPC::NotFound then failure(:NOT_FOUND, "Order not found")
      when GRPC::InvalidArgument then failure(:INVALID, error.details, order)
      when GRPC::Aborted, GRPC::Unavailable, GRPC::DeadlineExceeded
        failure(:RETRY, "We could not confirm the payment. Try again; you will not be charged twice.", order)
      else raise error
      end
    end

    def refused(error, order)
      if error.details.include?("insufficient funds")
        failure(:INSUFFICIENT_FUNDS, "Your J-Wallet balance does not cover this order", order)
      else
        current = Checkout.find_order(core, order.id, deadline: core_deadline) || order
        failure(:NOT_PAYABLE, "This order can no longer be paid", current)
      end
    end

    def failure(code, message, order = nil)
      { order:, payment: nil, payment_attempt: nil, errors: [user_error(code.to_s, message)] }
    end
  end
end
