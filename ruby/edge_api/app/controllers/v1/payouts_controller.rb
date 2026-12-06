# frozen_string_literal: true

module V1
  # GET /v1/payouts, GET /v1/payouts/:id (with its components). Payouts are
  # created by the daily payout schedule, not by the merchant.
  class PayoutsController < BaseController
    def index
      page = CoreClient.payouts.list_payouts(
        V1::ListPayoutsRequest.new(merchant_id:, limit: integer_param(:limit, required: false) || 0,
                                   starting_after: params[:starting_after].to_s),
        deadline: CoreClient.deadline
      )
      render json: { object: "list", url: v1_payouts_path, has_more: page.has_more,
                     data: page.payouts.map { |payout| versioned(PayoutPresenter.call(payout)) } }
    end

    def show
      explained = CoreClient.payouts.explain_payout(V1::ExplainPayoutRequest.new(payout_id: params[:id].to_s),
                                                    deadline: CoreClient.deadline)
      unless explained.payout.merchant_id == merchant_id
        raise api_error(404, "invalid_request_error", "resource_missing", "payout #{params[:id]} not found", param: "id")
      end

      render_resource(PayoutPresenter.with_components(explained))
    end
  end
end
