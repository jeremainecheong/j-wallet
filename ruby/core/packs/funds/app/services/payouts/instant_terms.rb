# frozen_string_literal: true

require "yaml"

module Payouts
  # The price and limits of an instant payout (config/instant_payouts.yml).
  module InstantTerms
    CONFIG = YAML.safe_load_file(File.expand_path("../../../config/instant_payouts.yml", __dir__)).freeze
    FEE_BPS = CONFIG.dig("fee", "bps")
    FEE_MINIMUM = CONFIG.dig("fee", "minimum")
    MAXIMUM = CONFIG.fetch("maximum")
    DAILY_COUNT = CONFIG.fetch("daily_count")
    DAILY_AMOUNT = CONFIG.fetch("daily_amount")
    DAY_START = Sequel.lit("date_trunc('day', now() AT TIME ZONE 'America/Chicago') AT TIME ZONE 'America/Chicago'")

    module_function

    # Rounded half up, like every other fee.
    def fee(gross) = [((gross * FEE_BPS) + 5_000) / 10_000, FEE_MINIMUM].max

    # What is left of today's allowance: [payouts, minor units]. Counted by
    # what was asked for, as Stripe does, so one that fell back still counts.
    def left_today(db, merchant_id, currency)
      today = db[PAYOUTS].where(merchant_id:, currency:, requested_method: "INSTANT").where { created_at >= DAY_START }
      count, used = today.get([Sequel.lit("count(*)").as(:count),
                               Sequel.lit("coalesce(sum(amount + fee + waived_fee), 0)::INT8").as(:used)])
      [[DAILY_COUNT - count, 0].max, [DAILY_AMOUNT - used, 0].max]
    end
  end
end
