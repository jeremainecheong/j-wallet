# frozen_string_literal: true

require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for spending and budgets (packs/spending).
    class SpendingService < Jwallet::Core::V1::SpendingService::Service
      include GrpcSupport

      DEFAULT_MONTHS = 6

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def get_spending(request, _call)
        spending_errors do
          months = Spending.months(@db, wallet_id: request.wallet_id, time_zone: request.time_zone,
                                        months: request.months.zero? ? DEFAULT_MONTHS : request.months)
          budgets = Spending.budgets(@db, wallet_id: request.wallet_id).map { budget_proto(it, months.last) }
          V1::GetSpendingResponse.new(months: months.map { month_proto(it) }, budgets:)
        end
      end

      def set_budget(request, _call)
        spending_errors do
          Spending.set_budget(@db, wallet_id: request.wallet_id, amount_minor: request.amount_minor, time_zone: request.time_zone,
                                   merchant_id: request.merchant_id.empty? ? nil : request.merchant_id)
          V1::SetBudgetResponse.new
        end
      end

      def check_budgets(request, _call)
        spending_errors do
          looked_at, told = Spending.check_budgets(@db, limit: request.limit.zero? ? 200 : request.limit)
          V1::CheckBudgetsResponse.new(looked_at:, told:)
        end
      end

      private

      def spending_errors(&)
        handle(&)
      rescue Spending::NotFound => e
        fail_with GRPC::NotFound, e.message, "resource_missing"
      rescue Spending::InvalidRequest => e
        fail_with GRPC::InvalidArgument, e.message, "parameter_invalid"
      rescue Spending::TooMany => e
        fail_with GRPC::FailedPrecondition, e.message, "too_many_budgets"
      end

      def month_proto(month)
        shops = month.shops.map do |shop|
          V1::ShopSpending.new(merchant_id: shop[:merchant_id], merchant_name: shop[:merchant_name],
                               amount_minor: shop[:amount], purchases: shop[:purchases])
        end
        V1::SpendingMonth.new(month: month.month, amount_minor: month.amount, purchases: month.purchases, shops:)
      end

      def budget_proto(budget, month)
        shop = budget[:merchant_id]
        spent = shop ? month.shops.find { it[:merchant_id] == shop }.to_h.fetch(:amount, 0) : month.amount
        V1::Budget.new(merchant_id: shop.to_s, merchant_name: budget[:merchant_name].to_s, amount_minor: budget[:amount],
                       spent_minor: spent)
      end
    end
  end
end
