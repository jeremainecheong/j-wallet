# frozen_string_literal: true

require_relative "grpc_support"
require_relative "refund_proto"

module Jwallet
  module Core
    # gRPC transport for staff's decisions about fraud (packs/risk_desk) and
    # each shop's own view of it.
    class RiskService < Jwallet::Core::V1::RiskService::Service
      include GrpcSupport
      include RefundProto

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def decide_risk_review(request, _call)
        as_staff do
          decision = RiskDesk.decide(@db, **staff(request), review_id: request.review_id, approve: request.approve,
                                                            note: request.note, remember: request.remember.to_a.uniq)
          V1::DecideRiskReviewResponse.new(status: decision.status, refunds: decision.refunds.map { refund_proto(it) })
        end
      end

      def add_risk_entry(request, _call)
        as_staff do
          id = RiskDesk.add_entry(@db, **staff(request), kind: request.kind, value: request.value, trust: request.trust,
                                                         note: request.note)
          V1::AddRiskEntryResponse.new(id:)
        end
      end

      def remove_risk_entry(request, _call)
        as_staff do
          RiskDesk.remove_entry(@db, **staff(request), id: request.id)
          V1::RemoveRiskEntryResponse.new
        end
      end

      def try_risk_rule(request, _call)
        as_staff do
          trial = RiskDesk.try_rule(@db, token: request.operator_token, rule: rule(request))
          amount = V1::Money.new(amount_minor: trial.matched_amount, currency: "USD")
          V1::TryRiskRuleResponse.new(**trial.to_h, matched_amount: amount)
        end
      end

      def add_risk_rule(request, _call)
        as_staff { V1::AddRiskRuleResponse.new(id: RiskDesk.add_rule(@db, **staff(request), rule: rule(request))) }
      end

      def remove_risk_rule(request, _call)
        as_staff do
          RiskDesk.remove_rule(@db, **staff(request), id: request.id)
          V1::RemoveRiskRuleResponse.new
        end
      end

      def get_shop_protection(request, _call)
        handle { protection(Merchants.find!(@db, request.merchant_id)) }
      end

      def update_shop_protection(request, _call)
        handle do
          merchant = Merchants.find!(@db, request.merchant_id)
          guest_limit = request.guest_limit.zero? ? nil : request.guest_limit
          Risk::Shops.update(@db, merchant[:id], strictness: request.strictness, guest_limit:, by: request.actor)
          protection(merchant)
        rescue Risk::Shops::Invalid => e
          fail_with GRPC::InvalidArgument, e.message, "parameter_invalid"
        end
      end

      private

      def as_staff(&)
        handle(&)
      rescue RiskDesk::InvalidRequest => e
        fail_with GRPC::InvalidArgument, e.message, "parameter_invalid"
      rescue RiskDesk::Refused => e
        fail_with GRPC::FailedPrecondition, e.message, e.code
      end

      def staff(request) = { token: request.operator_token, ip: request.ip }

      def rule(request)
        given = request.rule or raise ArgumentError, "rule is required"
        conditions = given.conditions.map { { "signal" => it.signal, "op" => it.op, "value" => it.value } }
        { name: given.name, operation: given.operation, action: given.action, conditions: }
      end

      def protection(merchant)
        settings = Risk::Shops.settings(@db, merchant[:id])
        seen = Risk::Shops.overview(@db, merchant[:id])
        usd = ->(amount) { V1::Money.new(amount_minor: amount, currency: "USD") }
        counts = seen.slice(:checked, :stopped, :checking)
        V1::ShopProtection.new(strictness: settings[:strictness], guest_limit: settings[:guest_limit].to_i, **counts,
                               stopped_amount: usd[seen[:stopped_amount]], checking_amount: usd[seen[:checking_amount]],
                               payments: seen[:payments].map { payment(it) })
      end

      def payment(row)
        V1::ProtectedPayment.new(order_id: row[:order_id], status: row[:status], reasons: row[:reasons],
                                 amount: V1::Money.new(amount_minor: row[:amount], currency: row[:currency]),
                                 created_at_unix: row[:created_at].to_i)
      end
    end
  end
end
