# frozen_string_literal: true

module Mutations
  # The buyer approves an order with a funding source. For WALLET this pays
  # the order in full in one core transaction (PayWithWallet). CARD arrives
  # with the Stripe payment workflow.
  #
  # Retrying with the same idempotency key never pays twice: core claims
  # (actor, operation, key) in the same transaction as the payment.
  class ApproveOrder < BaseMutation
    description "Pay an order as the signed-in buyer"

    argument :order_id, ID, required: true
    argument :funding_kind, Types::FundingKindEnum, required: true
    argument :idempotency_key, String,
             required: true,
             description: "One per checkout attempt; reuse it when retrying an attempt whose outcome is unknown"

    field :order, Types::OrderType
    field :payment, Types::PaymentType
    field :errors, [Types::UserErrorType], null: false

    def resolve(order_id:, funding_kind:, idempotency_key:)
      buyer_id = buyer_id!
      return failure(:INVALID, "idempotency_key must be 1 to 255 characters") unless idempotency_key.length.between?(1, 255)
      return failure(:UNSUPPORTED, Checkout::CARD_PENDING_REASON) unless funding_kind == "WALLET"

      order = Checkout.find_order(core, order_id, deadline: core_deadline)
      return failure(:NOT_FOUND, "Order not found") unless order

      pay_with_wallet(buyer_id, order, idempotency_key)
    end

    private

    def pay_with_wallet(buyer_id, order, key)
      response = core.orders.pay_with_wallet(wallet_payment_request(buyer_id, order, key), deadline: core_deadline)
      { order: response.order, payment: wallet_payment(response), errors: [] }
    rescue GRPC::FailedPrecondition => e
      refused(e, order)
    rescue GRPC::NotFound
      failure(:NOT_FOUND, "Order not found")
    rescue GRPC::InvalidArgument => e
      failure(:INVALID, e.details)
    rescue GRPC::Aborted, GRPC::Unavailable, GRPC::DeadlineExceeded
      failure(:RETRY, "We could not confirm the payment. Try again; you will not be charged twice.", order)
    end

    def wallet_payment(response) = { id: response.payment_id, funding_kind: "WALLET", amount: response.order.amount }

    def wallet_payment_request(buyer_id, order, key)
      wallet_id = Checkout.wallet_id(core, buyer_id:, currency: order.amount.currency, deadline: core_deadline)
      Jwallet::Core::V1::PayWithWalletRequest.new(
        idempotency: Jwallet::Core::V1::IdempotencyContext.new(actor: "buyer:#{buyer_id}", key:),
        order_id: order.id, wallet_id:
      )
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
      { order:, payment: nil, errors: [user_error(code.to_s, message)] }
    end
  end
end
