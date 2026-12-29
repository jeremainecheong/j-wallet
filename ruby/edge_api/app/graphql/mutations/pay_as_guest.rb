# frozen_string_literal: true

module Mutations
  # Pays an order by card without an account. The order id is what allows it,
  # as with orderPreview: whoever has the checkout address may pay. The same
  # attempt, workflow and "never charged twice" rules as ApproveOrder's CARD.
  class PayAsGuest < BaseMutation
    include OrderRefusals

    V1 = Jwallet::Core::V1

    description "Pay an order by card without signing in"

    argument :order_id, ID, required: true
    argument :stripe_payment_method_id, String,
             required: true, description: "A PaymentMethod from Stripe.js, or a Stripe test id such as pm_card_visa"
    argument :receipt_email, String, required: false, description: "Where to send the receipt"
    argument :expected_minor, GraphQL::Types::BigInt,
             required: false, description: "The order's amount as shown; refused with PRICE_CHANGED if it is another by now"
    argument :idempotency_key, String,
             required: true,
             description: "One per checkout attempt; reuse it when retrying an attempt whose outcome is unknown"

    field :order, Types::OrderType
    field :payment_attempt, Types::PaymentAttemptType
    field :guest_token, String, description: "Pass to Query.guestPayment to follow the payment"
    field :errors, [Types::UserErrorType], null: false

    def resolve(order_id:, stripe_payment_method_id:, idempotency_key:, receipt_email: nil, expected_minor: 0)
      return failure(:INVALID, "idempotency_key must be 1 to 255 characters") unless idempotency_key.length.between?(1, 255)
      return failure(:INVALID, "stripePaymentMethodId is required") if stripe_payment_method_id.empty?
      return failure(:RATE_LIMITED, "Too many payments. Wait a few minutes and try again.") unless within_limit?(:guest_payment)

      if SharedDemo.on? && receipt_email.present?
        return failure(:INVALID, "The shared demo sends no receipts. Leave the email empty.")
      end

      order = Checkout.find_order(core, order_id, deadline: core_deadline)
      return failure(:NOT_FOUND, "Order not found") unless order

      order = Checkout.use_prepaid(core, order, buyer_id: nil, use: false, deadline: core_deadline)
      idempotency = V1::IdempotencyContext.new(actor: "guest:#{order.id}", key: idempotency_key)
      pay(order, V1::StartCardPaymentRequest.new(idempotency:, order_id: order.id, stripe_payment_method_id:,
                                                 receipt_email: receipt_email.to_s.strip, expected_minor:))
    rescue GRPC::BadStatus => e
      core_refusal(e, order)
    end

    private

    def pay(order, request)
      attempt = core.card_payments.start_card_payment(request, deadline: core_deadline).attempt
      context.fetch(:workflows).start(attempt)
      { order: Checkout.find_order(core, order.id, deadline: core_deadline) || order, payment_attempt: attempt,
        guest_token: context.fetch(:guest_tokens).issue(attempt.attempt_id), errors: [] }
    rescue GRPC::InvalidArgument => e
      return failure(:INVALID, "Check the email address for your receipt.", order) if e.details.include?("receipt_email")

      core_refusal(e, order)
    rescue GRPC::BadStatus => e
      core_refusal(e, order)
    rescue Temporalio::Error
      failure(:RETRY, "We could not start the card payment. Try again; you will not be charged twice.", order)
    end

    def failure(code, message, order = nil)
      { order:, payment_attempt: nil, guest_token: nil, errors: [user_error(code.to_s, message)] }
    end
  end
end
