# frozen_string_literal: true

require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for merchant payouts. The orchestrator's payout workflow
    # is its only caller.
    class PayoutsService < Jwallet::Core::V1::PayoutsService::Service
      include GrpcSupport

      STATUSES = %w[PENDING TRANSFERRED PAID FAILED RELEASED].to_h { |s| [s, :"PAYOUT_STATUS_#{s}"] }.freeze

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def list_due_payouts(request, _call)
        payouts do
          ids = Payouts.due(@db, currency: request.currency, minimum: [request.minimum_minor, 1].max)
          V1::ListDuePayoutsResponse.new(merchant_ids: ids)
        end
      end

      def create_payout(request, _call)
        payouts do
          result = Payouts.create(@db, **idempotency(request), merchant_id: request.merchant_id, currency: request.currency,
                                                               minimum: [request.minimum_minor, 1].max)
          next V1::CreatePayoutResponse.new(skipped_reason: result.fetch("reason")) unless result["payout_id"]

          V1::CreatePayoutResponse.new(payout: payout_proto(result))
        end
      end

      def get_payout(request, _call)
        payouts { V1::GetPayoutResponse.new(payout: payout_proto(Payouts.to_h(Payouts.find!(@db, request.id)))) }
      end

      def list_payouts(request, _call)
        payouts do
          rows, has_more = Payouts.list(@db, merchant_id: request.merchant_id, limit: request.limit,
                                             starting_after: request.starting_after)
          V1::ListPayoutsResponse.new(payouts: rows.map { payout_proto(it) }, has_more:)
        end
      end

      def record_payout_transfer(request, _call)
        payouts do
          result = Payouts.record_transfer(@db, payout_id: request.payout_id, stripe_transfer_id: request.stripe_transfer_id)
          V1::RecordPayoutTransferResponse.new(payout: payout_proto(result))
        end
      end

      def record_payout_sent(request, _call)
        payouts do
          result = Payouts.record_payout_sent(@db, payout_id: request.payout_id, stripe_payout_id: request.stripe_payout_id)
          V1::RecordPayoutSentResponse.new(payout: payout_proto(result))
        end
      end

      def mark_payout_paid(request, _call)
        payouts do
          result = Payouts.mark_paid(@db, payout_id: request.payout_id, stripe_payout_id: request.stripe_payout_id)
          V1::MarkPayoutPaidResponse.new(payout: payout_proto(result))
        end
      end

      def mark_payout_failed(request, _call)
        payouts do
          result = Payouts.mark_failed(@db, payout_id: request.payout_id, failure_code: request.failure_code)
          V1::MarkPayoutFailedResponse.new(payout: payout_proto(result))
        end
      end

      def release_payout(request, _call)
        payouts do
          reversal = request.stripe_reversal_id.empty? ? nil : request.stripe_reversal_id
          V1::ReleasePayoutResponse.new(payout: payout_proto(Payouts.release(@db, payout_id: request.payout_id,
                                                                                  stripe_reversal_id: reversal)))
        end
      end

      def explain_payout(request, _call)
        payouts do
          result = Payouts.explain(@db, request.payout_id)
          summary = Payouts.summary(@db, request.payout_id)
          V1::ExplainPayoutResponse.new(
            payout: payout_proto(result.fetch("payout")), complete: result.fetch("complete"),
            components_total_minor: result.fetch("components_total_minor"),
            components: result.fetch("components").map { |c| V1::PayoutComponent.new(**c.transform_keys(&:to_sym)) },
            summary: V1::PayoutSummary.new(**summary.transform_keys(&:to_sym))
          )
        end
      end

      def list_payout_transactions(request, _call)
        payouts do
          payout, lines, has_more = Payouts.transactions(@db, request.payout_id, limit: request.limit,
                                                                                 starting_after: request.starting_after)
          V1::ListPayoutTransactionsResponse.new(
            payout: payout_proto(payout), has_more:,
            transactions: lines.map { V1::PayoutTransaction.new(**it.transform_keys(&:to_sym)) }
          )
        end
      end

      private

      def payouts(&)
        handle(&)
      rescue Payouts::NotFound => e
        raise GRPC::NotFound, e.message
      rescue Payouts::InvalidRequest => e
        raise GRPC::InvalidArgument, e.message
      rescue Payouts::Conflict => e
        raise GRPC::FailedPrecondition, e.message
      end

      def payout_proto(hash)
        V1::Payout.new(
          id: hash.fetch("payout_id"), merchant_id: hash.fetch("merchant_id"), stripe_account_id: hash.fetch("stripe_account_id"),
          amount: V1::Money.new(amount_minor: hash.fetch("amount_minor"), currency: hash.fetch("currency")),
          status: STATUSES.fetch(hash.fetch("status")), component_count: hash.fetch("component_count"),
          journal_id: hash.fetch("journal_id"), stripe_transfer_id: hash["stripe_transfer_id"].to_s,
          stripe_payout_id: hash["stripe_payout_id"].to_s, stripe_reversal_id: hash["stripe_reversal_id"].to_s,
          failure_code: hash["failure_code"].to_s, created_at: hash["created_at"].to_s,
          paid_at: hash["paid_at"].to_s
        )
      end
    end
  end
end
