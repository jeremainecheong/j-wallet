# frozen_string_literal: true

module Mutations
  # The buyer approves an order with a funding source.
  #
  # WALLET pays a CAPTURE order in full in one core transaction (PayWithWallet).
  # CARD asks core to start a card payment attempt (the order becomes APPROVED)
  # and starts PaymentWorkflow for it; the payload returns the attempt, which
  # the client polls with Query.paymentAttempt.
  # SPLIT pays a CAPTURE order partly from the wallet and the rest by card:
  # core records the plan the buyer approved, then executes exactly that plan
  # (holds the wallet leg, starts the card attempt). If the card is declined
  # the hold is released and the order can be paid again; if the balance no
  # longer covers the wallet leg the plan fails and nothing is charged.
  #
  # Retrying with the same idempotency key never pays twice: core claims
  # (actor, operation, key) in the same transaction as the effect, and the
  # workflow id is derived from the attempt.
  class ApproveOrder < BaseMutation
    include OrderRefusals

    V1 = Jwallet::Core::V1

    description "Pay an order as the signed-in buyer"

    argument :order_id, ID, required: true
    argument :funding_kind, Types::FundingKindEnum, required: true
    argument :idempotency_key, String,
             required: true,
             description: "One per checkout attempt; reuse it when retrying an attempt whose outcome is unknown"
    argument :stripe_payment_method_id, String,
             required: false,
             description: "For CARD and SPLIT: a PaymentMethod from Stripe.js, or a Stripe test id such as pm_card_visa"
    argument :saved_payment_method_id, ID,
             required: false,
             description: "For CARD and SPLIT: one of the buyer's saved cards, instead of stripePaymentMethodId"
    argument :wallet_amount_minor, GraphQL::Types::BigInt,
             required: false,
             description: "For SPLIT: how much comes from the wallet (default: all it can); the card pays the rest"

    argument :expected_minor, GraphQL::Types::BigInt,
             required: false,
             description: "What was left to pay as shown (Order.due); refused with PRICE_CHANGED if it is another by now"
    argument :use_prepaid, Boolean,
             required: false,
             description: "Whether to spend first what the buyer paid the shop ahead, with gift cards and deals. " \
                          "An order it covers completely is for payWithPrepaid."
    argument :reward_minor, GraphQL::Types::BigInt,
             required: false,
             description: "For WALLET and CARD: how much of the reward to use, at most orderReward.usable (default: none). \
A card pays the rest, which must be at least 50 minor units"

    field :order, Types::OrderType
    field :payment, Types::PaymentType, description: "Set when the money moved at once (WALLET)"
    field :payment_attempt, Types::PaymentAttemptType, description: "Set for CARD and SPLIT; poll it for the outcome"
    field :funding_plan, Types::FundingPlanType, description: "Set for SPLIT"
    field :reward, Types::RewardOutcomeType, description: "WALLET: what the payment used and earned, when the shop has rewards. \
For CARD and SPLIT read earnedReward once the attempt is through"
    field :errors, [Types::UserErrorType], null: false

    def resolve(order_id:, funding_kind:, idempotency_key:, stripe_payment_method_id: nil, saved_payment_method_id: nil,
                wallet_amount_minor: nil, reward_minor: 0, expected_minor: 0, use_prepaid: false)
      buyer_id = buyer_id!
      return failure(:INVALID, "idempotency_key must be 1 to 255 characters") unless idempotency_key.length.between?(1, 255)

      order = Checkout.find_order(core, order_id, deadline: core_deadline)
      return failure(:NOT_FOUND, "Order not found") unless order

      if saved_payment_method_id
        card = SavedCards.resolve(core, buyer_id:, id: saved_payment_method_id, deadline: core_deadline)
        return failure(:NOT_FOUND, "That card is not on your account", order) unless card

        stripe_payment_method_id = card[:stripe_payment_method_id]
        @stripe_customer_id = card[:stripe_customer_id]
      end

      order = Checkout.use_prepaid(core, order, buyer_id:, use: use_prepaid, deadline: core_deadline)
      @actor = "buyer:#{buyer_id}"
      @key = idempotency_key
      @expected_minor = expected_minor
      case funding_kind
      when "CARD" then pay_with_card(order, stripe_payment_method_id.to_s, reward_minor)
      when "SPLIT" then pay_split(buyer_id, order, stripe_payment_method_id.to_s, wallet_amount_minor)
      else pay_with_wallet(buyer_id, order, reward_minor)
      end
    rescue GRPC::BadStatus => e
      core_refusal(e, order)
    end

    LIVE_ATTEMPT = %i[CARD_PAYMENT_STATUS_PENDING CARD_PAYMENT_STATUS_REQUIRES_ACTION CARD_PAYMENT_STATUS_UNKNOWN
                      CARD_PAYMENT_STATUS_AUTHORIZED CARD_PAYMENT_STATUS_CAPTURE_REQUESTED].freeze

    private

    def idempotency = V1::IdempotencyContext.new(actor: @actor, key: @key)

    def pay_with_wallet(buyer_id, order, reward_minor)
      wallet_id = Checkout.wallet_id(core, buyer_id:, currency: order.amount.currency, deadline: core_deadline)
      request = Jwallet::Core::V1::PayWithWalletRequest.new(idempotency:, order_id: order.id, wallet_id:, reward_minor:,
                                                            expected_minor: @expected_minor)
      response = core.orders.pay_with_wallet(request, deadline: core_deadline)
      payment = { id: response.payment_id, funding_kind: "WALLET", amount: Checkout.due(response.order) }
      { order: response.order, payment:, payment_attempt: nil, errors: [],
        reward: response.reward && { outcome: response.reward, currency: order.amount.currency } }
    rescue GRPC::BadStatus => e
      core_refusal(e, order)
    end

    def pay_with_card(order, payment_method_id, reward_minor)
      return failure(:INVALID, "stripePaymentMethodId is required for CARD", order) if payment_method_id.empty?

      request = Jwallet::Core::V1::StartCardPaymentRequest.new(idempotency:, order_id: order.id,
                                                               stripe_payment_method_id: payment_method_id,
                                                               stripe_customer_id: @stripe_customer_id.to_s,
                                                               buyer_id: buyer_id!, reward_minor:,
                                                               expected_minor: @expected_minor)
      attempt = core.card_payments.start_card_payment(request, deadline: core_deadline).attempt
      context.fetch(:workflows).start(attempt)
      current = Checkout.find_order(core, order.id, deadline: core_deadline) || order
      { order: current, payment: nil, payment_attempt: attempt, errors: [] }
    rescue GRPC::FailedPrecondition => e
      resume_card_payment(order, payment_method_id) || core_refusal(e, order)
    rescue GRPC::BadStatus => e
      core_refusal(e, order)
    rescue Temporalio::Error
      # The attempt is committed but its workflow did not start. Retrying with
      # the same key returns the same attempt and starts the workflow.
      failure(:RETRY, "We could not start the card payment. Try again; you will not be charged twice.", order)
    end

    # A retry with a new key (another tab, a reload that lost the key) while
    # this buyer's earlier attempt is still live: hand back that attempt
    # instead of "can no longer be paid", and start its workflow if the
    # first start was lost (only a PENDING attempt can be in that state).
    def resume_card_payment(order, payment_method_id)
      attempt = core.card_payments.get_card_payment(Jwallet::Core::V1::GetCardPaymentRequest.new(order_id: order.id),
                                                    deadline: core_deadline).attempt
      return unless attempt.kind == "ORDER" && LIVE_ATTEMPT.include?(attempt.status)
      return unless Checkout.own_attempt?(core, attempt, buyer_id: buyer_id!, deadline: core_deadline)
      unless attempt.stripe_payment_method_id == payment_method_id
        return failure(:NOT_PAYABLE, "A card payment for this order is already in progress", order)
      end

      context.fetch(:workflows).start(attempt) if attempt.status == :CARD_PAYMENT_STATUS_PENDING
      { order: Checkout.find_order(core, order.id, deadline: core_deadline) || order, payment: nil,
        payment_attempt: attempt, errors: [] }
    rescue GRPC::NotFound
      nil
    end

    def pay_split(buyer_id, order, payment_method_id, wallet_amount)
      return failure(:INVALID, "stripePaymentMethodId is required for SPLIT", order) if payment_method_id.empty?
      unless order.intent == :ORDER_INTENT_CAPTURE
        return failure(:NOT_PAYABLE, "Only orders paid at once can be split; pay this one by card", order)
      end

      # Core checks that the two parts add up to the price, so the price is settled here.
      price = Checkout.due(order).amount_minor
      unless [0, price].include?(@expected_minor)
        return failure(:PRICE_CHANGED, "The price has changed since you opened this page. Nothing was charged.", order)
      end

      wallet_id = Checkout.wallet_id(core, buyer_id:, currency: order.amount.currency, deadline: core_deadline)
      wallet_amount ||= suggested_wallet_leg(order, wallet_id)
      unless wallet_amount.positive? && wallet_amount < price
        return failure(:INVALID, "walletAmountMinor must be more than 0 and less than the order amount", order)
      end

      start_split(approve_and_execute(order, buyer_id, wallet_id, wallet_amount, payment_method_id), order)
    rescue GRPC::BadStatus => e
      core_refusal(e, order)
    rescue Temporalio::Error
      failure(:RETRY, "We could not start the card payment. Try again; you will not be charged twice.", order)
    end

    def suggested_wallet_leg(order, wallet_id)
      balance = core.wallet.get_balance(V1::GetBalanceRequest.new(wallet_id:), deadline: core_deadline).available
      Checkout.wallet_leg(order, balance.amount_minor)
    end

    # Both steps reuse the buyer's idempotency key (core scopes keys by
    # operation), so a retry replays the same plan instead of approving a new one.
    def approve_and_execute(order, buyer_id, wallet_id, wallet_amount, payment_method_id)
      core.funding.approve_funding_plan(
        V1::ApproveFundingPlanRequest.new(idempotency:, order_id: order.id, buyer_id:, wallet_id:,
                                          wallet_amount_minor: wallet_amount, stripe_payment_method_id: payment_method_id,
                                          card_amount_minor: Checkout.due(order).amount_minor - wallet_amount),
        deadline: core_deadline
      )
      core.funding.execute_funding_plan(V1::ExecuteFundingPlanRequest.new(idempotency:, order_id: order.id),
                                        deadline: core_deadline)
    end

    def start_split(executed, order)
      return plan_failed(executed.plan, current(order)) if executed.plan.status == "FAILED"

      context.fetch(:workflows).start(executed.card_attempt)
      attempt = Checkout.find_attempt(core, executed.card_attempt.attempt_id, deadline: core_deadline)
      { order: current(order), payment: nil, payment_attempt: attempt, funding_plan: executed.plan, errors: [] }
    end

    def plan_failed(plan, order)
      failure(:INSUFFICIENT_FUNDS, "Your J-Wallet balance no longer covers its part of this order", order)
        .merge(funding_plan: plan)
    end

    def current(order) = Checkout.find_order(core, order.id, deadline: core_deadline) || order

    def failure(code, message, order = nil)
      { order:, payment: nil, payment_attempt: nil, funding_plan: nil, errors: [user_error(code.to_s, message)] }
    end
  end
end
