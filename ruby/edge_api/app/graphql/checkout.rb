# frozen_string_literal: true

# Checkout reads and the wallet payment, as calls to core. Shared by the query
# and mutation resolvers so both see the same funding rules.
module Checkout
  V1 = Jwallet::Core::V1

  module_function

  # The order, or nil when core has none with this id.
  def find_order(core, order_id, deadline:)
    core.orders.get_order(V1::GetOrderRequest.new(id: order_id), deadline:).order
  rescue GRPC::NotFound, GRPC::InvalidArgument
    nil
  end

  # The buyer's wallet in the order's currency and what it holds, as
  # { id:, available: }, opened on first use. Opening is idempotent in core
  # (one wallet per owner and currency).
  def wallet(core, buyer_id:, currency:, deadline:)
    opened = core.wallet.open_wallet(V1::OpenWalletRequest.new(owner_id: buyer_id, currency:), deadline:)
    # A core from before OpenWallet returned the balance (mid-deploy) leaves it out.
    available = opened.available ||
                core.wallet.get_balance(V1::GetBalanceRequest.new(wallet_id: opened.wallet_id), deadline:).available
    { id: opened.wallet_id, available: }
  end

  def wallet_id(core, buyer_id:, currency:, deadline:)
    core.wallet.open_wallet(V1::OpenWalletRequest.new(owner_id: buyer_id, currency:), deadline:).wallet_id
  end

  # reward: how much of the order the shop's reward can cover, when paid from
  # the balance.
  def funding_options(core, buyer_id:, order:, deadline:, reward: 0)
    wallet = wallet_option(core, buyer_id:, order:, deadline:, reward:)
    [wallet, card_option(order), split_option(order, wallet[:available], reward:)]
  end

  # What the order's shop offers this buyer (anyone before sign-in), as core's
  # answer, or nil. Rewards are an extra: when core cannot say, checkout goes
  # on without them.
  def reward(core, order_id:, buyer_id:, deadline:)
    found = core.rewards.get_order_reward(V1::GetOrderRewardRequest.new(order_id:, buyer_id: buyer_id.to_s), deadline:)
    found if found.reward
  rescue GRPC::BadStatus => e
    Rails.logger.warn("rewards left out of checkout: #{e.class}") unless e.is_a?(GRPC::NotFound) || e.is_a?(GRPC::InvalidArgument)
    nil
  end

  # The attempt, or nil when core has none with this id.
  def find_attempt(core, attempt_id, deadline:)
    core.card_payments.get_card_payment(V1::GetCardPaymentRequest.new(attempt_id:), deadline:).attempt
  rescue GRPC::NotFound, GRPC::InvalidArgument
    nil
  end

  def own_attempt?(core, attempt, buyer_id:, deadline:)
    return attempt.buyer_id.casecmp?(buyer_id) unless attempt.buyer_id.empty?
    return false if attempt.wallet_id.empty?

    attempt.wallet_id == wallet_id(core, buyer_id:, currency: attempt.amount.currency, deadline:)
  end

  # Wallet payments take the money at once, so they suit CAPTURE orders only.
  def payable?(order)
    order.status == :ORDER_STATUS_CREATED && order.intent == :ORDER_INTENT_CAPTURE
  end

  # Cards can also authorize now and let the merchant capture later.
  def card_payable?(order) = order.status == :ORDER_STATUS_CREATED

  def wallet_option(core, buyer_id:, order:, deadline:, reward:)
    wallet_id, available = wallet(core, buyer_id:, currency: order.amount.currency, deadline:).values_at(:id, :available)
    enabled = payable?(order) && available.amount_minor >= order.amount.amount_minor - reward
    reason = if !card_payable?(order) then "This order cannot be paid"
             elsif !payable?(order) then "This order needs a card"
             elsif !enabled then "Your balance does not cover this order"
             end
    { kind: "WALLET", wallet_id:, available:, enabled:, disabled_reason: reason }
  end

  # Part from the wallet, the rest by card, for a CAPTURE order the balance
  # covers only in part. The suggested split spends the whole balance; the
  # buyer may choose a smaller wallet leg (ApproveOrder walletAmountMinor).
  # Rewards need the whole order paid from the balance, so a split has none.
  def split_option(order, available, reward:)
    amount = order.amount.amount_minor
    balance = available.amount_minor
    enabled = payable?(order) && balance.positive? && balance < amount - reward
    reason = if !card_payable?(order) then "This order cannot be paid"
             elsif !payable?(order) then "This order needs a card"
             elsif balance.zero? then "Your J-Wallet balance is empty"
             elsif !enabled then "Your balance covers this order"
             end
    currency = order.amount.currency
    legs = enabled ? { wallet_amount: money(balance, currency), card_amount: money(amount - balance, currency) } : {}
    { kind: "SPLIT", wallet_id: nil, available:, enabled:, disabled_reason: reason, **legs }
  end

  def money(amount_minor, currency) = V1::Money.new(amount_minor:, currency:)

  def card_option(order)
    enabled = card_payable?(order)
    { kind: "CARD", wallet_id: nil, available: nil, enabled:, disabled_reason: enabled ? nil : "This order cannot be paid" }
  end
end
