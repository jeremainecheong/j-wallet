# frozen_string_literal: true

module V1
  # GET /v1/plans: the plans on sale.
  class PlansController < BaseController
    def index
      plans = CoreClient.billing.list_plans(V1::ListPlansRequest.new, deadline: CoreClient.deadline).plans
      render json: { "object" => "list", "data" => plans.map { versioned(BillingPresenter.plan(it)) }, "has_more" => false }
    end
  end
end
