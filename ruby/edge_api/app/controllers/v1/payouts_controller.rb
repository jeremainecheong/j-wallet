# frozen_string_literal: true

module V1
  # GET /v1/payouts, GET /v1/payouts/:id (with its components). Payouts are
  # created by the daily payout schedule, not by the merchant.
  class PayoutsController < BaseController
    def index
      page = paged do |cursor|
        CoreClient.payouts.list_payouts(V1::ListPayoutsRequest.new(merchant_id:, **cursor), deadline: CoreClient.deadline)
      end
      render_list(v1_payouts_path, page.payouts.map { |payout| PayoutPresenter.call(payout) }, has_more: page.has_more)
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
