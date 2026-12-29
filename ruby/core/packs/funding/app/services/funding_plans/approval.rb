# frozen_string_literal: true

require "securerandom"

module FundingPlans
  # Records the plan a buyer approved. Approval checks that the plan is well
  # formed (legs add up to the order amount, the wallet is the buyer's and in
  # the order's currency) but claims no money: the balance may change before
  # execution, which then fails rather than changing the plan.
  class Approval
    OPERATION = "funding_plans.approve"
    # Final for the key: see Idempotency.settle.
    REFUSALS = Risk::REFUSALS

    def initialize(db)
      @db = db
    end

    def call(actor:, key:, order_id:, buyer_id:, wallet_id:, wallet_amount:, stripe_payment_method_id:, card_amount:)
      params = { order_id:, buyer_id:, wallet_id:, wallet_amount:, stripe_payment_method_id:, card_amount: }
      validate_shape!(params)
      risk = check(actor, key, params)
      plan = Idempotency.settle(@db, actor:, operation: OPERATION, key:, params:, refusals: REFUSALS) { approve(risk, **params) }
      risk.record(plan["id"])
      plan
    end

    private

    # The card decides which rules apply; a plan without one is a payment from
    # the balance.
    def check(actor, key, params)
      if params[:card_amount].positive?
        Risk.check(operation: "card_payment", actor:, key:, card: params[:stripe_payment_method_id],
                   **params.slice(:order_id, :buyer_id))
      else
        Risk.check(operation: "wallet_payment", actor:, key:, order_id: params[:order_id], from_wallet_id: params[:wallet_id])
      end
    end

    def approve(risk, order_id:, buyer_id:, wallet_id:, wallet_amount:, stripe_payment_method_id:, card_amount:)
      order = Orders.lock!(@db, order_id)
      validate_order!(order, wallet_amount + card_amount)
      refuse_order_being_paid!(order)
      validate_wallet!(wallet_id, buyer_id, order[:currency]) if wallet_amount.positive?
      risk.enforce!(@db, **order.slice(:amount, :currency, :merchant_id))
      risk.review!(@db)

      @db[TABLE].where(order_id:, status: "APPROVED").update(status: "SUPERSEDED")
      plan_id = SecureRandom.uuid
      @db[TABLE].insert(id: plan_id, order_id:, buyer_id:, currency: order[:currency],
                        wallet_id: wallet_amount.positive? ? wallet_id : nil, wallet_amount:,
                        stripe_payment_method_id: card_amount.positive? ? stripe_payment_method_id : nil, card_amount:)
      Orders.approve_plan!(@db, order) { buyer_id }
      FundingPlans.to_h(FundingPlans.find!(@db, plan_id))
    end

    def validate_shape!(params)
      raise InvalidRequest, "buyer_id must be a UUID" unless Jwallet::Shared::Ids.uuid?(params[:buyer_id])

      wallet_amount = params[:wallet_amount]
      card_amount = params[:card_amount]
      unless [wallet_amount, card_amount].all? { |amount| amount.is_a?(Integer) && !amount.negative? }
        raise InvalidRequest, "leg amounts must be non-negative integers in minor units"
      end
      raise InvalidRequest, "a plan needs at least one leg" if (wallet_amount + card_amount).zero?
      raise InvalidRequest, "the wallet leg needs a wallet_id" if wallet_amount.positive? && params[:wallet_id].to_s.empty?

      validate_card_leg!(card_amount, params[:stripe_payment_method_id]) if card_amount.positive?
    end

    def validate_card_leg!(amount, stripe_payment_method_id)
      minimum = Payments::CardPayments::MINIMUM
      raise InvalidRequest, "the card leg must be at least #{minimum} minor units" if amount < minimum
      raise InvalidRequest, "the card leg needs a stripe_payment_method_id" if stripe_payment_method_id.to_s.empty?
    end

    def validate_order!(order, total)
      raise Orders::NotPayable, "order #{order[:id]} is #{order[:status]}" unless %w[CREATED APPROVED].include?(order[:status])
      unless SUPPORTED_INTENTS.include?(order[:intent])
        raise InvalidRequest,
              "funding plans support #{SUPPORTED_INTENTS.join(', ')} orders"
      end
      raise InvalidRequest, "legs add up to #{total}, the order is for #{Orders.due(order)}" unless total == Orders.due(order)
    end

    # An APPROVED order may only change plans while its plan has not started.
    # Otherwise a payment is under way (an executing plan, or a card payment
    # made without a plan), and a second plan would charge the buyer twice.
    def refuse_order_being_paid!(order)
      return if order[:status] == "CREATED" || !@db[TABLE].where(order_id: order[:id], status: "APPROVED").empty?

      raise Orders::NotPayable, "order #{order[:id]} is already being paid"
    end

    def validate_wallet!(wallet_id, buyer_id, currency)
      wallet = Wallet.find!(@db, wallet_id)
      raise InvalidRequest, "wallet #{wallet_id} does not belong to the buyer" unless wallet[:owner_id] == buyer_id
      raise InvalidRequest, "wallet holds #{wallet[:currency]}, the order is in #{currency}" unless wallet[:currency] == currency
    end
  end
end
