# frozen_string_literal: true

# Payment execution. Phase 1 pays orders from a buyer's wallet balance; card
# payments through Stripe join in phase 3.
module Payments
  TABLE = Sequel[:payments][:payments]
  EVENTS_TOPIC = "jwallet.payments.v1"

  class InvalidRequest < StandardError; end

  module_function

  # Pays a CREATED order in full from a wallet, once per idempotency key.
  # Returns {"payment_id", "journal_id", "order_id", "fee_minor"}.
  def pay_with_wallet(db, actor:, key:, order_id:, wallet_id:)
    WalletPayment.new(db).call(actor:, key:, order_id:, wallet_id:)
  end

  # The platform fee for an amount, in minor units, rounded half up.
  def fee_for(amount_minor, fee_bps)
    ((amount_minor * fee_bps) + 5_000) / 10_000
  end
end
