# frozen_string_literal: true

# Checkout reads and the wallet payment, as calls to core. Shared by the query
# and mutation resolvers so both see the same funding rules.
module Checkout
  V1 = Jwallet::Core::V1
  # The least Stripe charges to a card, in minor units ($0.50). Core refuses
  # less (Payments::CardPayments::MINIMUM).
  CARD_MINIMUM = 50
  TOO_SMALL = "This order is too small for a card"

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

  # What the shop behind an order (order_id:), a payment link
  # (payment_link_code:) or a till sale (till_sale_code:) offers this buyer, or anyone before sign-in, as core's
  # answer, or nil: its reward, and what this buyer paid it ahead. Both are
  # extras: when core cannot say, checkout goes on without them.
  def offer(core, buyer_id:, deadline:, **subject)
    core.rewards.get_order_reward(V1::GetOrderRewardRequest.new(**subject, buyer_id: buyer_id.to_s), deadline:)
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

  # What a balance or a card still has to pay, once gift cards and deals have covered their part.
  def due(order) = money(order.amount.amount_minor - order.prepaid_minor, order.amount.currency)

  # The order with everything the buyer paid the shop ahead put on it, or taken
  # off, so nobody pays with what somebody else put there. One that cannot change
  # any more stays as it is, so that repeating a payment finds the first one.
  def use_prepaid(core, order, buyer_id:, use:, deadline:)
    return order unless order.status == :ORDER_STATUS_CREATED && (use || order.prepaid_minor.positive?)

    core.prepaid.use_prepaid(V1::UsePrepaidRequest.new(order_id: order.id, buyer_id: buyer_id.to_s, use:), deadline:).order
  rescue GRPC::FailedPrecondition
    order
  end

  # Wallet payments take the money at once, so they suit CAPTURE orders only.
  def payable?(order)
    order.status == :ORDER_STATUS_CREATED && order.intent == :ORDER_INTENT_CAPTURE
  end

  # Cards can also authorize now and let the merchant capture later.
  def card_payable?(order) = order.status == :ORDER_STATUS_CREATED

  def wallet_option(core, buyer_id:, order:, deadline:, reward:)
    wallet_id, available = wallet(core, buyer_id:, currency: order.amount.currency, deadline:).values_at(:id, :available)
    enabled = payable?(order) && available.amount_minor >= due(order).amount_minor - reward
    reason = if !card_payable?(order) then "This order cannot be paid"
             elsif !payable?(order) then "This order needs a card"
             elsif !enabled then "Your balance does not cover this order"
             end
    { kind: "WALLET", wallet_id:, available:, enabled:, disabled_reason: reason }
  end

  # Part from the wallet, the rest by card, for a CAPTURE order the balance
  # covers only in part. The suggested split spends the balance; the buyer may
  # choose a smaller wallet leg (ApproveOrder walletAmountMinor). Rewards need
  # the whole order paid from the balance, so a split has none.
  def split_option(order, available, reward:)
    amount = due(order).amount_minor
    balance = available.amount_minor
    from_wallet = wallet_leg(order, balance)
    covered = balance >= amount - reward
    enabled = payable?(order) && from_wallet.positive? && !covered
    reason = if !card_payable?(order) then "This order cannot be paid"
             elsif !payable?(order) then "This order needs a card"
             elsif balance.zero? then "Your J-Wallet balance is empty"
             elsif covered then "Your balance covers this order"
             elsif !enabled then TOO_SMALL
             end
    currency = order.amount.currency
    legs = enabled ? { wallet_amount: money(from_wallet, currency), card_amount: money(amount - from_wallet, currency) } : {}
    { kind: "SPLIT", wallet_id: nil, available:, enabled:, disabled_reason: reason, **legs }
  end

  # The most of an order the wallet can pay in a split: the balance, less
  # whatever the card needs to be charged at all.
  def wallet_leg(order, balance) = [balance, due(order).amount_minor - CARD_MINIMUM].min

  def money(amount_minor, currency) = V1::Money.new(amount_minor:, currency:)

  def card_option(order)
    reason = if !card_payable?(order) then "This order cannot be paid"
             elsif due(order).amount_minor < CARD_MINIMUM then TOO_SMALL
             end
    { kind: "CARD", wallet_id: nil, available: nil, enabled: reason.nil?, disabled_reason: reason }
  end
end
