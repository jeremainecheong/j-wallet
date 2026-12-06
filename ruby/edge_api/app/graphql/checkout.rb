# frozen_string_literal: true

# Checkout reads and the wallet payment, as calls to core. Shared by the query
# and mutation resolvers so both see the same funding rules.
module Checkout
  V1 = Jwallet::Core::V1
  CARD_PENDING_REASON = "Card payments arrive with Stripe"

  module_function

  # The order, or nil when core has none with this id.
  def find_order(core, order_id, deadline:)
    core.orders.get_order(V1::GetOrderRequest.new(id: order_id), deadline:).order
  rescue GRPC::NotFound, GRPC::InvalidArgument
    nil
  end

  # The buyer's wallet in the order's currency, opened on first use. Opening
  # is idempotent in core (one wallet per owner and currency).
  def wallet_id(core, buyer_id:, currency:, deadline:)
    core.wallet.open_wallet(V1::OpenWalletRequest.new(owner_id: buyer_id, currency:), deadline:).wallet_id
  end

  def funding_options(core, buyer_id:, order:, deadline:)
    [wallet_option(core, buyer_id:, order:, deadline:), card_option]
  end

  def payable?(order)
    order.status == :ORDER_STATUS_CREATED && order.intent == :ORDER_INTENT_CAPTURE
  end

  def wallet_option(core, buyer_id:, order:, deadline:)
    wallet_id = wallet_id(core, buyer_id:, currency: order.amount.currency, deadline:)
    available = core.wallet.get_balance(V1::GetBalanceRequest.new(wallet_id:), deadline:).available
    enabled = payable?(order) && available.amount_minor >= order.amount.amount_minor
    reason = if !payable?(order) then "This order cannot be paid"
             elsif !enabled then "Your balance does not cover this order"
             end
    { kind: "WALLET", wallet_id:, available:, enabled:, disabled_reason: reason }
  end

  def card_option
    { kind: "CARD", wallet_id: nil, available: nil, enabled: false, disabled_reason: CARD_PENDING_REASON }
  end
end
