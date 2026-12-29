# frozen_string_literal: true

module V1
  # GET /v1/payouts, GET /v1/payouts/:id (with its summary and components),
  # GET /v1/payouts/:id/transactions (sale by sale). Payouts are created by
  # the daily payout schedule, not by the merchant.
  class PayoutsController < BaseController
    # A busy shop's payout is thousands of lines, and accounting wants them all.
    TRANSACTIONS_MAX = 1000

    def index
      page = paged do |cursor|
        CoreClient.payouts.list_payouts(V1::ListPayoutsRequest.new(merchant_id:, **cursor), deadline: CoreClient.deadline)
      end
      render_list(v1_payouts_path, page.payouts.map { |payout| PayoutPresenter.call(payout) }, has_more: page.has_more)
    end

    def show
      explained = CoreClient.payouts.explain_payout(V1::ExplainPayoutRequest.new(payout_id: params[:id].to_s),
                                                    deadline: CoreClient.deadline)
      own_payout!(explained.payout)
      render_resource(PayoutPresenter.with_components(explained))
    end

    def transactions
      page = paged(max: TRANSACTIONS_MAX) do |cursor|
        CoreClient.payouts.list_payout_transactions(
          V1::ListPayoutTransactionsRequest.new(payout_id: params[:id].to_s, **cursor), deadline: CoreClient.deadline
        )
      end
      own_payout!(page.payout)
      currency = page.payout.amount.currency
      render_list(transactions_v1_payout_path(params[:id]),
                  page.transactions.map { |line| PayoutPresenter.transaction(line, currency) }, has_more: page.has_more)
    end

    private

    def own_payout!(payout)
      return if payout.merchant_id == merchant_id

      raise api_error(404, "invalid_request_error", "resource_missing", "payout #{params[:id]} not found", param: "id")
    end
  end
end
