# frozen_string_literal: true

module Mutations
  # Pays an order with gift cards and deals alone. Whoever has the order's
  # address may pay it, as with orderPreview: a signed-in buyer with what is
  # theirs, anyone with the gift cards whose code is on the order.
  class PayWithPrepaid < BaseMutation
    include OrderRefusals

    V1 = Jwallet::Core::V1

    description "Pay an order that gift cards and deals cover completely"

    argument :order_id, ID, required: true
    argument :expected_minor, GraphQL::Types::BigInt,
             required: true, description: "The order's amount as shown; refused with PRICE_CHANGED if it is another by now"
    argument :receipt_email, String, required: false, description: "Without an account: where to send the receipt"
    argument :idempotency_key, String, required: true, description: "One per attempt; reuse it when retrying"

    field :order, Types::OrderType
    field :payment_id, ID, description: "Set when it is paid"
    field :errors, [Types::UserErrorType], null: false

    def resolve(order_id:, expected_minor:, idempotency_key:, receipt_email: nil)
      buyer_id = context[:buyer_id].to_s
      problem = problem_with(buyer_id, idempotency_key, receipt_email)
      return problem if problem

      order = Checkout.find_order(core, order_id, deadline: core_deadline)
      return failure(:NOT_FOUND, "Order not found") unless order

      order = Checkout.use_prepaid(core, order, buyer_id:, use: true, deadline: core_deadline)
      return changed(order) unless [order.amount.amount_minor, order.prepaid_minor].uniq == [expected_minor] || paid?(order)

      actor = buyer_id.empty? ? "guest:#{order.id}" : "buyer:#{buyer_id}"
      pay(order, V1::PayWithPrepaidRequest.new(idempotency: V1::IdempotencyContext.new(actor:, key: idempotency_key), buyer_id:,
                                               order_id: order.id, expected_minor:, receipt_email: receipt_email.to_s.strip))
    rescue GRPC::BadStatus => e
      core_refusal(e, order)
    end

    private

    def problem_with(buyer_id, key, email)
      if !key.length.between?(1, 255)
        failure(:INVALID, "idempotency_key must be 1 to 255 characters")
      elsif buyer_id.empty? && !within_limit?(:guest_payment)
        failure(:RATE_LIMITED, "Too many payments. Wait a few minutes and try again.")
      elsif SharedDemo.on? && email.present?
        failure(:INVALID, "The shared demo sends no receipts. Leave the email empty.")
      end
    end

    # A repeat of a payment that went through: core answers with the first one.
    def paid?(order) = order.status == :ORDER_STATUS_COMPLETED

    def pay(order, request)
      paid = core.prepaid.pay_with_prepaid(request, deadline: core_deadline)
      { order: paid.order, payment_id: paid.payment_id, errors: [] }
    rescue GRPC::InvalidArgument => e
      return failure(:INVALID, "Check the email address for your receipt.", order) if e.details.include?("receipt_email")

      core_refusal(e, order)
    rescue GRPC::BadStatus => e
      core_refusal(e, order)
    end

    def changed(order)
      failure(:PREPAID_CHANGED, "What you paid ahead does not cover this any more. Nothing was charged.", order)
    end

    def failure(code, message, order = nil) = { order:, payment_id: nil, errors: [user_error(code.to_s, message)] }
  end
end
