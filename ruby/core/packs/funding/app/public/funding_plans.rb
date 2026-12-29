# frozen_string_literal: true

# Funding plans: how a buyer pays an order, split between their wallet balance
# and a card. Planning and fulfilment are separate steps (MaplePay guide,
# chapter 02):
#
# 1. options    offers plans from the wallet's current balance. Offering is
#               not claiming: nothing is reserved.
# 2. approve    records the plan the buyer chose. The order becomes APPROVED.
# 3. execute    carries out exactly that plan. The wallet leg is claimed
#               inside the transaction (held, or paid outright if there is no
#               card leg) and the card leg becomes a card payment attempt.
#               A plan that can no longer be honoured fails; execution never
#               moves an amount from one instrument to another.
# 4. settlement the card attempt's outcome either pays the merchant from both
#               legs or releases the hold and reopens the order, so the buyer
#               can choose again.
#
# Each public method opens its own retrying transaction, except the
# settlement handlers, which run inside card payments' transaction.
module FundingPlans
  TABLE = Sequel[:orders][:funding_plans]
  EVENTS_TOPIC = "jwallet.payments.v1"
  # Split execution captures immediately. Authorize-then-capture of a wallet
  # leg would need a wallet authorization model, which J-Wallet does not have.
  SUPPORTED_INTENTS = %w[CAPTURE].freeze

  class NotFound < StandardError; end
  class InvalidRequest < StandardError; end

  module_function

  # Offers the ways the buyer could fund an order: the wallet alone if its
  # balance covers the amount, the card alone if one is given, and wallet
  # plus card when the balance covers part of it. Returns an Array of Hashes
  # with "kind", "wallet_amount_minor" and "card_amount_minor".
  def options(db, order_id:, wallet_id:, stripe_payment_method_id: nil)
    order = Orders.find!(db, order_id)
    wallet = Wallet.find!(db, wallet_id)
    unless wallet[:currency] == order[:currency]
      raise InvalidRequest,
            "wallet holds #{wallet[:currency]}, the order is in #{order[:currency]}"
    end

    Planner.options(amount: Orders.due(order), balance: Wallet.balance(db, wallet_id).amount_minor,
                    card: !stripe_payment_method_id.to_s.empty?)
  end

  # Records the buyer's choice, once per idempotency key, and marks the order
  # APPROVED. An earlier approval of the same order that has not started
  # executing is superseded. Returns the plan as a Hash (see to_h).
  def approve(db, actor:, key:, order_id:, buyer_id:, wallet_id: nil, wallet_amount: 0, stripe_payment_method_id: nil,
              card_amount: 0)
    Approval.new(db).call(actor:, key:, order_id:, buyer_id:, wallet_id:, wallet_amount:, stripe_payment_method_id:,
                          card_amount:)
  end

  # Executes the order's approved plan, once per idempotency key. Returns
  # {"funding_plan" => plan Hash, "payment_attempt" => nil or the card
  # attempt to run}. When an attempt is returned, the caller starts
  # PaymentWorkflow for it, as for any card payment.
  def execute(db, actor:, key:, order_id:)
    Execution.new(db).call(actor:, key:, order_id:)
  end

  # Fails plans approved more than older_than seconds ago that were never
  # executed, and reopens their orders so the buyer can pay again. Approval
  # claims no money, so there is nothing to give back. Returns how many.
  def expire_unexecuted(db, older_than:, limit: 200)
    Expiry.new(db).call(older_than:, limit:)
  end

  def find!(db, plan_id)
    raise NotFound, "funding plan #{plan_id} not found" unless Jwallet::Shared::Ids.uuid?(plan_id)

    db[TABLE].where(id: plan_id).first or raise NotFound, "funding plan #{plan_id} not found"
  end

  # The order's most recent plan, or nil.
  def latest_for_order(db, order_id)
    return nil unless Jwallet::Shared::Ids.uuid?(order_id)

    db[TABLE].where(order_id:).reverse(:approved_at).first
  end

  # The card payments settlement handler for attempts with a funding_plan_id.
  def settlement = Settlement

  def to_h(row)
    {
      "id" => row[:id], "order_id" => row[:order_id], "buyer_id" => row[:buyer_id], "currency" => row[:currency],
      "wallet_id" => row[:wallet_id], "wallet_amount_minor" => row[:wallet_amount],
      "stripe_payment_method_id" => row[:stripe_payment_method_id], "card_amount_minor" => row[:card_amount],
      "status" => row[:status], "payment_attempt_id" => row[:payment_attempt_id], "failure_code" => row[:failure_code]
    }
  end
end
