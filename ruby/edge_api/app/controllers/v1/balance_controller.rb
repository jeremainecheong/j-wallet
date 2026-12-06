# frozen_string_literal: true

module V1
  # GET /v1/balance?currency=usd: where the merchant's money is, by bucket.
  # pending is captured but not yet released to available; available is what
  # the next payout takes; held and reserved are unavailable (disputes,
  # manual holds, rolling reserves) but still the merchant's. A hold is not a
  # fee: total does not change when money moves between buckets.
  class BalanceController < BaseController
    def show
      currency = params.fetch(:currency, "usd").to_s
      unless currency.match?(/\A[a-zA-Z]{3}\z/)
        raise api_error(400, "invalid_request_error", "parameter_invalid", "currency must be an ISO 4217 code",
                        param: "currency")
      end

      balances = CoreClient.funds.get_merchant_balances(
        V1::GetMerchantBalancesRequest.new(merchant_id:, currency: currency.upcase), deadline: CoreClient.deadline
      )
      render_resource(
        { "object" => "balance", "currency" => currency.downcase }.merge(
          %w[pending available held reserved total].to_h { |bucket| [bucket, balances.public_send(bucket).amount_minor] }
        )
      )
    end
  end
end
