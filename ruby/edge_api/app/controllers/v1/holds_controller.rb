# frozen_string_literal: true

module V1
  # GET /v1/holds?status=active&currency=usd: money set aside from the
  # merchant's balance (disputes, manual holds, rolling reserves) and when it
  # comes back. Read only: holds are placed and released by J-Wallet.
  class HoldsController < BaseController
    STATUSES = { "active" => :HOLD_STATUS_ACTIVE, "released" => :HOLD_STATUS_RELEASED,
                 "consumed" => :HOLD_STATUS_CONSUMED }.freeze

    def index
      holds = CoreClient.funds.list_holds(
        V1::ListHoldsRequest.new(merchant_id:, currency: currency_param, status: status_param), deadline: CoreClient.deadline
      ).holds
      render json: { object: "list", url: v1_holds_path, has_more: false,
                     data: holds.map { |hold| versioned(present(hold)) } }
    end

    private

    def present(hold)
      { "id" => hold.id, "object" => "hold", "kind" => hold.kind.to_s.delete_prefix("HOLD_KIND_").downcase,
        "amount" => hold.amount.amount_minor, "currency" => hold.amount.currency.downcase, "reason" => hold.reason,
        "status" => hold.status.to_s.delete_prefix("HOLD_STATUS_").downcase,
        "source_type" => hold.reference_type.presence, "source" => hold.reference_id.presence,
        "release_after" => hold.release_after.presence && Time.iso8601(hold.release_after).to_i }
    end

    def status_param
      return :HOLD_STATUS_UNSPECIFIED if params[:status].blank?

      STATUSES.fetch(params[:status].to_s) do
        raise api_error(400, "invalid_request_error", "parameter_invalid",
                        "status must be one of #{STATUSES.keys.join(', ')}", param: "status")
      end
    end

    def currency_param
      return "" if params[:currency].blank?
      unless params[:currency].to_s.match?(/\A[a-zA-Z]{3}\z/)
        raise api_error(400, "invalid_request_error", "parameter_invalid", "currency must be an ISO 4217 code", param: "currency")
      end

      params[:currency].to_s.upcase
    end
  end
end
