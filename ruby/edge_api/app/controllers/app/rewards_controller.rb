# frozen_string_literal: true

module App
  # /app/organisations/:organisation_id/rewards: what a shop gives buyers back
  # for paying from their balance. merchant_id picks which of the
  # organisation's merchants, as on the billing page.
  #
  #   GET     terms now (null when off), how they are doing, and the shop's
  #           rates, so the page can set the cost against the fees saved
  #   PUT     start, or replace the terms: kind (stamps or cashback), currency,
  #           every and reward_amount or percent_bps, min_purchase, expiry_months
  #   DELETE  stop; buyers keep what they have earned
  class RewardsController < BaseController
    NUMBERS = { every: :every, reward_amount: :reward_amount_minor, percent_bps: :percent_bps,
                min_purchase: :min_purchase_minor, expiry_months: :expiry_months }.freeze

    before_action { @organisation = request.get? ? require_membership! : require_permission!("account.manage") }

    def show
      found = CoreClient.rewards.get_rewards(V1::GetRewardsRequest.new(merchant_id:), deadline:)
      rates = CoreClient.billing.get_billing(V1::GetBillingRequest.new(merchant_id:), deadline:).rates
      render json: { **RewardsPresenter.call(found), "rates" => BillingPresenter.rates(rates) }
    end

    def update
      program = V1::RewardProgram.new(kind: string_param(:kind).upcase, currency: string_param(:currency).upcase,
                                      **NUMBERS.to_h { |param, field| [field, number(param)] })
      CoreClient.rewards.set_reward_program(V1::SetRewardProgramRequest.new(merchant_id:, actor: "user:#{user_id}", program:),
                                            deadline:)
      record("rewards.changed", target: string_param(:kind).downcase)
      show
    end

    def destroy
      CoreClient.rewards.end_reward_program(V1::EndRewardProgramRequest.new(merchant_id:), deadline:)
      record("rewards.stopped")
      show
    end

    private

    def merchant_id = merchant_of(@organisation)

    # A whole number, 0 when left out. Core says which numbers make sense.
    def number(name)
      value = params[name].presence or return 0
      number = Integer(value.to_s, 10, exception: false)
      return number if number&.between?(0, 1_000_000_000)

      raise api_error(400, "invalid_request_error", "parameter_invalid", "#{name} must be a whole number", param: name.to_s)
    end
  end
end
