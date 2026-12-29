# frozen_string_literal: true

require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for the funding pack: top-ups and funding plans. Like
    # StartCardPayment, the RPCs that create a card attempt return it and the
    # caller starts PaymentWorkflow.
    class FundingService < Jwallet::Core::V1::FundingService::Service
      include GrpcSupport

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def plan_funding(request, _call)
        funding_handle do
          options = FundingPlans.options(@db, order_id: request.order_id, wallet_id: request.wallet_id,
                                              stripe_payment_method_id: request.stripe_payment_method_id)
          currency = Orders.find!(@db, request.order_id)[:currency]
          V1::PlanFundingResponse.new(options: options.map { |option| option_proto(option, currency) })
        end
      end

      def approve_funding_plan(request, _call)
        funding_handle do
          plan = FundingPlans.approve(
            @db, **idempotency(request),
                 order_id: request.order_id, buyer_id: request.buyer_id,
                 wallet_id: presence(request.wallet_id), wallet_amount: request.wallet_amount_minor,
                 stripe_payment_method_id: presence(request.stripe_payment_method_id), card_amount: request.card_amount_minor
          )
          V1::ApproveFundingPlanResponse.new(plan: plan_proto(plan))
        end
      end

      def execute_funding_plan(request, _call)
        funding_handle do
          result = FundingPlans.execute(@db, **idempotency(request), order_id: request.order_id)
          V1::ExecuteFundingPlanResponse.new(plan: plan_proto(result.fetch("funding_plan")),
                                             card_attempt: attempt_proto(result["payment_attempt"]))
        end
      end

      def get_funding_plan(request, _call)
        funding_handle do
          row = if request.id.empty?
                  FundingPlans.latest_for_order(@db, request.order_id) or
                    raise FundingPlans::NotFound, "order #{request.order_id} has no funding plan"
                else
                  FundingPlans.find!(@db, request.id)
                end
          V1::GetFundingPlanResponse.new(plan: plan_proto(FundingPlans.to_h(row)))
        end
      end

      def expire_funding_plans(request, _call)
        funding_handle do
          expired = FundingPlans.expire_unexecuted(@db, older_than: request.older_than_seconds)
          V1::ExpireFundingPlansResponse.new(expired:)
        end
      end

      def start_topup(request, _call)
        funding_handle do
          result = Topups.start(@db, **idempotency(request), wallet_id: request.wallet_id, amount: money(request.amount),
                                                             stripe_payment_method_id: request.stripe_payment_method_id)
          V1::StartTopupResponse.new(topup: topup_proto(result.fetch("topup")),
                                     card_attempt: attempt_proto(result["payment_attempt"]))
        end
      end

      def get_topup(request, _call)
        funding_handle { V1::GetTopupResponse.new(topup: topup_proto(Topups.to_h(Topups.find!(@db, request.id)))) }
      end

      private

      def funding_handle(&)
        handle(&)
      rescue FundingPlans::NotFound, Topups::NotFound => e
        raise GRPC::NotFound, e.message
      rescue FundingPlans::InvalidRequest, Topups::InvalidRequest => e
        raise GRPC::InvalidArgument, e.message
      end

      def presence(value) = value.to_s.empty? ? nil : value

      def minor(amount, currency) = V1::Money.new(amount_minor: amount, currency:)

      def option_proto(option, currency)
        V1::FundingOption.new(kind: :"FUNDING_PLAN_KIND_#{option['kind']}",
                              wallet_amount: minor(option["wallet_amount_minor"], currency),
                              card_amount: minor(option["card_amount_minor"], currency))
      end

      def plan_proto(plan)
        currency = plan["currency"]
        V1::FundingPlan.new(id: plan["id"], order_id: plan["order_id"], buyer_id: plan["buyer_id"],
                            wallet_id: plan["wallet_id"].to_s,
                            wallet_amount: minor(plan["wallet_amount_minor"], currency),
                            stripe_payment_method_id: plan["stripe_payment_method_id"].to_s,
                            card_amount: minor(plan["card_amount_minor"], currency), status: plan["status"],
                            payment_attempt_id: plan["payment_attempt_id"].to_s, failure_code: plan["failure_code"].to_s)
      end

      def attempt_proto(attempt)
        return nil unless attempt

        V1::CardAttemptToRun.new(attempt_id: attempt["attempt_id"], kind: attempt["kind"], order_id: attempt["order_id"].to_s,
                                 amount: minor(attempt["amount_minor"], attempt["currency"]),
                                 capture_method: attempt["capture_method"],
                                 stripe_payment_method_id: attempt["stripe_payment_method_id"],
                                 stripe_customer_id: attempt["stripe_customer_id"].to_s,
                                 created_at: attempt["created_at"].to_s)
      end

      def topup_proto(topup)
        V1::Topup.new(id: topup["id"], wallet_id: topup["wallet_id"], amount: minor(topup["amount_minor"], topup["currency"]),
                      status: topup["status"], payment_attempt_id: topup["payment_attempt_id"],
                      journal_id: topup["journal_id"].to_s)
      end
    end
  end
end
