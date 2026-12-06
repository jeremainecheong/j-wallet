# frozen_string_literal: true

require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for refunds (payments pack).
    class RefundsService < Jwallet::Core::V1::RefundsService::Service
      include GrpcSupport

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def create_refund(request, _call)
        handle do
          amount = request.amount && money(request.amount)
          refund = Refunds.create(@db, **idempotency(request), payment_id: request.payment_id, amount:, reason: request.reason)
          V1::CreateRefundResponse.new(refund: refund_proto(refund))
        end
      end

      def get_refund(request, _call)
        handle { V1::GetRefundResponse.new(refund: refund_proto(Refunds.find!(@db, request.id))) }
      end

      def list_refunds(request, _call)
        handle do
          payment = Payments.find!(@db, request.payment_id)
          V1::ListRefundsResponse.new(refunds: Refunds.for_payment(@db, payment[:id]).map { |refund| refund_proto(refund) },
                                      remaining: V1::Money.new(amount_minor: Refunds.remaining(@db, payment),
                                                               currency: payment[:currency]))
        end
      end

      def attach_stripe_refund(request, _call)
        handle do
          refund = Refunds.attach_stripe_refund(@db, refund_id: request.refund_id, stripe_refund_id: request.stripe_refund_id)
          V1::AttachStripeRefundResponse.new(refund: refund_proto(refund))
        end
      end

      def complete_card_refund(request, _call)
        handle do
          refund = Refunds.complete_card_refund(@db, refund_id: request.refund_id, stripe_refund_id: request.stripe_refund_id)
          V1::CompleteCardRefundResponse.new(refund: refund_proto(refund))
        end
      end

      def fail_card_refund(request, _call)
        handle do
          refund = Refunds.fail_card_refund(@db, refund_id: request.refund_id, failure_reason: request.failure_reason)
          V1::FailCardRefundResponse.new(refund: refund_proto(refund))
        end
      end

      private

      def refund_proto(refund)
        payment = Payments.find!(@db, refund["payment_id"])
        V1::Refund.new(
          merchant_id: payment[:merchant_id], stripe_payment_intent_id: payment[:stripe_payment_intent_id].to_s,
          payment_type: payment[:method],
          id: refund["id"], payment_id: refund["payment_id"], order_id: refund["order_id"],
          amount: V1::Money.new(amount_minor: refund["amount_minor"], currency: refund["currency"]),
          status: :"REFUND_STATUS_#{refund['status']}", reason: refund["reason"].to_s,
          failure_reason: refund["failure_reason"].to_s, journal_id: refund["journal_id"],
          resolution_journal_id: refund["resolution_journal_id"].to_s, stripe_refund_id: refund["stripe_refund_id"].to_s
        )
      end
    end
  end
end
