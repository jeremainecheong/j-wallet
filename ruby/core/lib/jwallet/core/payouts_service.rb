# frozen_string_literal: true

require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for merchant payouts. The orchestrator's payout workflow
    # carries them; the dashboard asks for one and sets the schedule.
    class PayoutsService < Jwallet::Core::V1::PayoutsService::Service
      include GrpcSupport

      STATUSES = %w[PENDING TRANSFERRED PAID FAILED RELEASED].to_h { |s| [s, :"PAYOUT_STATUS_#{s}"] }.freeze

      METHODS = Payouts::METHODS.to_h { |m| [m, :"PAYOUT_METHOD_#{m}"] }.freeze
      # Fields of a payout that are "" until they are known.
      TEXTS = %w[stripe_transfer_id stripe_payout_id stripe_reversal_id failure_code instant_failure_code bank_account_id
                 bank_name bank_last4 workflow_id created_at estimated_arrival paid_at failed_at released_at].freeze
      private_constant :TEXTS

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def list_due_payouts(request, _call)
        payouts do
          date = request.date.empty? ? Time.now.utc.to_date : Date.iso8601(request.date)
          ids = Payouts.due(@db, currency: request.currency, minimum: [request.minimum_minor, 1].max, date:,
                                 after: request.after_merchant_id[/.+/], limit: request.limit.nonzero?)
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

      def get_payout_options(request, _call)
        payouts do
          options = Payouts.options(@db, merchant_id: request.merchant_id, currency: request.currency).transform_keys(&:to_sym)
          bank, schedule = options.values_at(:bank, :schedule)
          V1::GetPayoutOptionsResponse.new(
            **options.except(:bank, :schedule, :blocked, :blocked_until, :instant_blocked),
            **options.slice(:blocked, :blocked_until, :instant_blocked).transform_values(&:to_s),
            bank: bank && V1::PayoutBank.new(**bank.transform_keys(&:to_sym)), schedule: schedule_proto(schedule)
          )
        end
      end

      def request_payout(request, _call)
        payouts do
          amount = money(request.amount)
          result = Payouts.request(@db, **idempotency(request), merchant_id: request.merchant_id, currency: amount.currency,
                                                                gross: amount.amount_minor, fee: request.fee_minor,
                                                                method: request["method"].to_s.delete_prefix("PAYOUT_METHOD_"),
                                                                requested_by: request.requested_by.then { it unless it.empty? })
          V1::RequestPayoutResponse.new(payout: payout_proto(result))
        end
      end

      def set_payout_schedule(request, _call)
        payouts do
          wanted = request.schedule or raise ArgumentError, "schedule is required"
          schedule = Payouts.set_schedule(@db, merchant_id: request.merchant_id, frequency: wanted.frequency.upcase,
                                               weekday: wanted.weekday, day_of_month: wanted.day_of_month,
                                               updated_by: request.updated_by.empty? ? nil : request.updated_by)
          V1::SetPayoutScheduleResponse.new(schedule: schedule_proto(schedule))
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
          arrival = Time.at(request.arrival_date).utc if request.arrival_date.positive?
          result = Payouts.record_payout_sent(@db, payout_id: request.payout_id, stripe_payout_id: request.stripe_payout_id,
                                                   estimated_arrival: arrival)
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

      def downgrade_payout(request, _call)
        payouts do
          attempt = request.stripe_payout_id.empty? ? nil : request.stripe_payout_id
          V1::DowngradePayoutResponse.new(payout: payout_proto(Payouts.downgrade(@db, payout_id: request.payout_id,
                                                                                      failure_code: request.failure_code,
                                                                                      stripe_payout_id: attempt)))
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
      rescue Payouts::Refused => e
        fail_with GRPC::FailedPrecondition, e.message, e.code
      rescue Payouts::Conflict => e
        raise GRPC::FailedPrecondition, e.message
      end

      def payout_proto(hash)
        V1::Payout.new(
          id: hash.fetch("payout_id"), merchant_id: hash.fetch("merchant_id"), stripe_account_id: hash.fetch("stripe_account_id"),
          amount: V1::Money.new(amount_minor: hash.fetch("amount_minor"), currency: hash.fetch("currency")),
          status: STATUSES.fetch(hash.fetch("status")), component_count: hash.fetch("component_count"),
          journal_id: hash.fetch("journal_id"), method: METHODS.fetch(hash.fetch("method")),
          requested_method: METHODS.fetch(hash.fetch("requested_method")), requested: hash.fetch("origin") == "REQUEST",
          sent_at: hash["transferred_at"].to_s,
          **hash.slice("fee_minor", "waived_fee_minor", "remainder_minor").transform_keys(&:to_sym),
          **TEXTS.to_h { |field| [field.to_sym, hash[field].to_s] }
        )
      end

      def schedule_proto(schedule)
        V1::PayoutSchedule.new(frequency: schedule.fetch("frequency").downcase, weekday: schedule["weekday"].to_i,
                               day_of_month: schedule["day_of_month"].to_i, next_run: schedule["next_run"].to_s)
      end
    end
  end
end
