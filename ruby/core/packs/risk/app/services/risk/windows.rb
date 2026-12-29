# frozen_string_literal: true

module Risk
  # Which earlier checks matter to each operation: whose, how far back, how many.
  module Windows
    MINUTE = 60
    HOUR = 60 * MINUTE
    DAY = 24 * HOUR
    # only: count just this operation.
    Window = Data.define(:part, :column, :seconds, :limit, :only) do
      def initialize(only: nil, **) = super
    end

    BUYER = Window.new(part: :buyer, column: :buyer_id, seconds: 365 * DAY, limit: 50)
    DEVICE = Window.new(part: :device, column: :device_key, seconds: DAY, limit: 40)
    ADDRESS = Window.new(part: :address, column: :address_key, seconds: HOUR, limit: 40)
    RECIPIENT = Window.new(part: :recipient, column: :counterparty_id, seconds: DAY, limit: 40)
    SHOP_NOW = Window.new(part: :shop, column: :merchant_id, seconds: 10 * MINUTE, limit: 60, only: "card_payment")
    SHOP_LATELY = Window.new(part: :shop, column: :merchant_id, seconds: 30 * DAY, limit: 500)

    BY_OPERATION = {
      "card_payment" => [BUYER, DEVICE, ADDRESS, SHOP_NOW],
      "wallet_payment" => [BUYER, DEVICE],
      "top_up" => [BUYER, DEVICE, ADDRESS],
      "transfer" => [BUYER, DEVICE, RECIPIENT],
      "payout" => [SHOP_LATELY]
    }.freeze

    # The windows that apply, with the value to look up in each.
    def self.for(attempt)
      BY_OPERATION.fetch(attempt.operation).filter_map do |window|
        key = attempt.public_send(window.column)
        [window, key] if key
      end
    end
  end
end
