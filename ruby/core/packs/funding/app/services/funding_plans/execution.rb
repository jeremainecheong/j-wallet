# frozen_string_literal: true

module FundingPlans
  # Carries out an order's approved plan in one transaction.
  #
  # Locks follow core's order: order (exclusive) -> plan (exclusive) ->
  # merchant (shared) -> wallet (shared) -> reward member (exclusive) ->
  # ledger balances (exclusive).
  class Execution
    OPERATION = "funding_plans.execute"

    def initialize(db)
      @db = db
    end

    def call(actor:, key:, order_id:)
      Jwallet::Shared::Db.transaction(@db) do
        Idempotency.run(@db, actor:, operation: OPERATION, key:, params: { order_id: }) { execute(order_id) }
      end
    end

    private

    def execute(order_id)
      order = Orders.lock!(@db, order_id)
      unless order[:status] == "APPROVED"
        raise Orders::NotPayable,
              "order #{order_id} is #{order[:status]}, approve a funding plan first"
      end

      plan = @db[TABLE].where(order_id:, status: "APPROVED").for_update.first or
        raise Orders::NotPayable, "order #{order_id} has no approved funding plan"
      merchant = Merchants.lock_payable!(@db, order[:merchant_id])
      wallet = lock_wallet(plan)

      attempt = carry_out(plan, order, merchant, wallet)
      { "funding_plan" => FundingPlans.to_h(FundingPlans.find!(@db, plan[:id])), "payment_attempt" => attempt }
    end

    # A plan whose wallet leg the balance no longer covers fails, and the
    # order goes back to CREATED so the buyer can choose again. Without this
    # the rollback would leave the order APPROVED with nothing executing,
    # which no payment path accepts.
    def carry_out(plan, order, merchant, wallet)
      @db.transaction(savepoint: true) do
        plan[:card_amount].zero? ? pay_from_wallet(plan, order, merchant, wallet) : start_card_leg(plan, wallet)
      end
    rescue Ledger::InsufficientFunds
      give_up!(plan, order, "insufficient_funds")
      nil
    end

    def give_up!(plan, order, failure_code)
      @db[TABLE].where(id: plan[:id]).update(status: "FAILED", failure_code:, completed_at: Sequel::CURRENT_TIMESTAMP)
      Orders.reopen!(@db, order[:id])
      Jwallet::Shared::Outbox.append(@db, topic: EVENTS_TOPIC, partition_key: order[:id], event_type: "payment.failed",
                                          payload: { order_id: order[:id], merchant_id: order[:merchant_id],
                                                     funding_plan_id: plan[:id], payment_attempt_id: nil, failure_code: })
    end

    def lock_wallet(plan)
      return nil if plan[:wallet_amount].zero?

      Wallet.lock_for_movement!(@db, [plan[:wallet_id]], plan[:currency]).first
    end

    # Wallet-only plan: pay now, no card attempt.
    def pay_from_wallet(plan, order, merchant, wallet)
      fee = Books.fees(plan, merchant)[:wallet]
      sale = Books::Sale.new(plan:, order:, merchant:)
      visit = Rewards.visit!(@db, merchant:, buyer_id: plan[:buyer_id], currency: plan[:currency])
      payment_id = Books.pay_wallet_leg!(@db, sale, wallet, fee:, source_account: wallet[:ledger_account_id])
      Orders.complete!(@db, order[:id], payment_id:)
      Books.record_visit!(visit, sale, payment_id, { wallet: fee })
      Payments::KeptBack.paid(@db, order[:id])
      @db[TABLE].where(id: plan[:id]).update(status: "SUCCEEDED", completed_at: Sequel::CURRENT_TIMESTAMP)
      nil
    end

    # Card or split plan: hold the wallet leg, then create the card attempt.
    # The order stays APPROVED until the attempt settles.
    def start_card_leg(plan, wallet)
      hold_journal_id = Books.hold!(@db, plan, wallet) if wallet
      stripe_customer_id = SavedPaymentMethods.customer_for(@db, buyer_id: plan[:buyer_id],
                                                                 stripe_payment_method_id: plan[:stripe_payment_method_id])
      attempt_id = Payments::CardPayments.insert_attempt!(
        @db, kind: "ORDER", order_id: plan[:order_id], wallet_id: nil, funding_plan_id: plan[:id], amount: plan[:card_amount],
             currency: plan[:currency], capture_method: "automatic", stripe_payment_method_id: plan[:stripe_payment_method_id],
             stripe_customer_id:, buyer_id: plan[:buyer_id]
      )
      @db[TABLE].where(id: plan[:id]).update(status: "EXECUTING", payment_attempt_id: attempt_id, hold_journal_id:)
      {
        "attempt_id" => attempt_id, "kind" => "capture", "order_id" => plan[:order_id], "amount_minor" => plan[:card_amount],
        "currency" => plan[:currency], "capture_method" => "automatic",
        "stripe_payment_method_id" => plan[:stripe_payment_method_id], "stripe_customer_id" => stripe_customer_id,
        "created_at" => Time.now.utc.iso8601
      }
    end
  end
end
