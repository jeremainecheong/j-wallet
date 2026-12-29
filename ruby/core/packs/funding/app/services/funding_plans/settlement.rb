# frozen_string_literal: true

module FundingPlans
  # Settles a plan when card payments reports its card attempt's outcome.
  # Registered with Payments::CardPayments as the "funding_plan" handler, so
  # it runs inside card payments' transaction, once per attempt. An UNKNOWN
  # outcome calls nothing: the hold stays until Stripe's answer is known.
  module Settlement
    module_function

    # The card leg was captured: pay the merchant both legs and complete the
    # order.
    def captured(db, attempt, capture)
      plan, order = lock(db, attempt)
      return unless plan[:status] == "EXECUTING"

      unless capture.fetch(:amount_minor) == plan[:card_amount]
        raise InvalidRequest,
              "attempt #{attempt[:id]} captured #{capture[:amount_minor]}, the plan's card leg is #{plan[:card_amount]}"
      end

      merchant = Merchants.find!(db, order[:merchant_id])
      visit = Rewards.visit!(db, merchant:, buyer_id: plan[:buyer_id], currency: plan[:currency])
      sale = Books::Sale.new(plan:, order:, merchant:)
      fees = Books.fees(plan, merchant)
      payment_id = Books.pay_card_leg!(db, sale, attempt, capture, fee: fees[:card])
      if plan[:wallet_amount].positive?
        wallet = Wallet.find!(db, plan[:wallet_id])
        Books.pay_wallet_leg!(db, sale, wallet, fee: fees[:wallet], source_account: Books.held_account(db, wallet))
      end
      Orders.complete!(db, order[:id], payment_id:)
      Books.record_visit!(visit, sale, payment_id, fees)
      finish(db, plan, "SUCCEEDED")
    end

    # The card leg was declined or canceled: give the wallet leg back, fail
    # the plan and reopen the order so the buyer can choose again. Nothing is
    # moved to another instrument.
    def failed(db, attempt)
      plan, order = lock(db, attempt)
      return unless plan[:status] == "EXECUTING"

      Books.release!(db, plan, Wallet.find!(db, plan[:wallet_id])) if plan[:wallet_amount].positive?
      Orders.reopen!(db, order[:id])
      finish(db, plan, "FAILED", failure_code: attempt[:failure_code] || attempt[:status])
      Jwallet::Shared::Outbox.append(db, topic: EVENTS_TOPIC, partition_key: order[:id], event_type: "payment.failed",
                                         payload: { order_id: order[:id], merchant_id: order[:merchant_id],
                                                    funding_plan_id: plan[:id], payment_attempt_id: attempt[:id],
                                                    failure_code: attempt[:failure_code] })
    end

    def lock(db, attempt)
      Jwallet::Shared::Db.require_transaction!(db)
      order = Orders.lock!(db, attempt[:order_id])
      plan = db[TABLE].where(id: attempt[:funding_plan_id]).for_update.first or
        raise NotFound, "funding plan #{attempt[:funding_plan_id]} not found"
      [plan, order]
    end

    def finish(db, plan, status, failure_code: nil)
      db[TABLE].where(id: plan[:id]).update(status:, failure_code:, completed_at: Sequel::CURRENT_TIMESTAMP)
    end
    private_class_method :lock, :finish
  end
end
