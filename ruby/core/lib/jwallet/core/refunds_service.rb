# frozen_string_literal: true

require_relative "grpc_support"
require_relative "refund_proto"

module Jwallet
  module Core
    # gRPC transport for refunds (payments pack).
    class RefundsService < Jwallet::Core::V1::RefundsService::Service
      include GrpcSupport
      include RefundProto

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def create_refund(request, _call)
        handle do
          amount = request.amount && money(request.amount)
          dispute_check = ->(payment_ids) { Disputes.refund_blocker(@db, payment_ids) }
          args = { **idempotency(request), amount:, reason: request.reason, dispute_check: }
          refunds = if request.order_id.empty?
                      Placement.refund(@db, payment_id: request.payment_id) do |db|
                        [Refunds.create(db, **args, payment_id: request.payment_id)].map { refund_proto(it, db) }
                      end
                    else
                      Placement.refund(@db, order_id: request.order_id) do |db|
                        Refunds.create_for_order(db, **args, order_id: request.order_id).map { refund_proto(it, db) }
                      end
                    end
          V1::CreateRefundResponse.new(refund: refunds.first, refunds:)
        end
      end

      def get_refund(request, _call)
        handle do
          Placement.read(@db, refund_id: request.id) do |cluster|
            V1::GetRefundResponse.new(refund: refund_proto(Refunds.find!(cluster.db, request.id), cluster.db))
          end
        end
      end

      def list_refunds(request, _call)
        return list_order_refunds(request.order_id) unless request.order_id.empty?

        handle do
          Placement.read(@db, payment_id: request.payment_id) do |cluster|
            payment = Payments.find!(cluster.db, request.payment_id)
            refunds = Refunds.for_payment(cluster.db, payment[:id]).map { refund_proto(it, cluster.db) }
            remaining = V1::Money.new(amount_minor: Refunds.remaining(cluster.db, payment), currency: payment[:currency])
            V1::ListRefundsResponse.new(refunds:, remaining:)
          end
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

      def list_order_refunds(order_id)
        handle do
          Placement.read(@db, order_id:) do |cluster|
            order = Orders.find!(cluster.db, order_id)
            payments = Payments.succeeded_for_order(cluster.db, order[:id])
            remaining = payments.sum { |payment| Refunds.remaining(cluster.db, payment) }
            V1::ListRefundsResponse.new(refunds: Refunds.for_order(cluster.db, order[:id]).map { refund_proto(it, cluster.db) },
                                        remaining: V1::Money.new(amount_minor: remaining, currency: order[:currency]))
          end
        end
      end
    end
  end
end
