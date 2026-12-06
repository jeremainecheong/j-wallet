# frozen_string_literal: true

module Identity
  # Wallet limits per tier, in minor units of the wallet's currency (the
  # sandbox treats every currency alike). nil means no limit. Windows are
  # rolling, per wallet.
  #
  # UNVERIFIED buyers may hold and top up a little and pay merchants, but not
  # send money to people. BASIC (a profile on file) lifts that a bit;
  # VERIFIED (an identity document check passed) removes the balance and
  # send-volume caps and keeps only per-transfer and top-up volume caps.
  module Limits
    WINDOW_DAYS = 30

    TABLE = {
      "UNVERIFIED" => { max_balance: 250_00, topup_window: 250_00, send_window: 0, max_send: 0 },
      "BASIC" => { max_balance: 2_000_00, topup_window: 2_000_00, send_window: 1_000_00, max_send: 500_00 },
      "VERIFIED" => { max_balance: nil, topup_window: 50_000_00, send_window: nil, max_send: 10_000_00 }
    }.freeze
    TIERS = TABLE.keys.freeze

    # What one buyer may do now: the tier's limits plus restricted products.
    Policy = Data.define(:buyer_id, :tier, :max_balance, :topup_window, :send_window, :max_send, :restricted) do
      def restricted?(product) = restricted.include?(product)
      def can_send? = max_send.positive?

      def limits_view
        { "max_balance_minor" => max_balance, "topup_window_minor" => topup_window,
          "send_window_minor" => send_window, "max_send_minor" => max_send, "window_days" => WINDOW_DAYS }
      end
    end

    module_function

    def policy(buyer_id:, tier:, restricted:)
      limits = TABLE.fetch(tier) { raise ArgumentError, "unknown tier #{tier}" }
      Policy.new(buyer_id:, tier:, restricted: restricted.freeze, **limits)
    end
  end
end
