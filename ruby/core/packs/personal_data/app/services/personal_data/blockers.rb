# frozen_string_literal: true

module PersonalData
  # Why an account cannot be deleted now. Each is something the buyer can
  # settle, or that settles by itself.
  module Blockers
    WALLETS = Sequel[:wallet][:wallets]
    ATTEMPTS = Sequel[:payments][:payment_attempts]
    PAYMENTS = Sequel[:payments][:payments]
    OVER = %w[CAPTURED DECLINED FAILED CANCELED].freeze
    DISPUTES_OVER = %w[WARNING_CLOSED WON LOST].freeze

    module_function

    # In the order a buyer would deal with them.
    def of(db, buyer_id) = queries(db, buyer_id).reject { |_, open| open.empty? }.keys

    def queries(db, buyer_id)
      wallets = db[WALLETS].where(owner_id: buyer_id).select(:id)
      attempts = db[ATTEMPTS].where(buyer_id:)
      # One index each: asked with OR, the database reads every payment there is.
      by_card = Sequel.~(payment_attempt_id: nil) & { payment_attempt_id: attempts.select(:id) }
      payments = [by_card, { wallet_id: wallets }, { buyer_id: }]
                 .map { db[PAYMENTS].where(it).select(:id) }.reduce(:union)
      { **balances(db, buyer_id, wallets),
        "payment_under_way" => attempts.exclude(status: OVER),
        **under_way(db, wallets, payments),
        "subscription_open" => db[Sequel[:subscriptions][:subscriptions]].where(buyer_id:).exclude(status: "CANCELED"),
        "account_stopped" => stops(db, buyer_id) }
    end

    # By our staff, or something of theirs that our staff still has to look at.
    def stops(db, buyer_id)
      waiting = db[Sequel[:risk][:reviews]].where(buyer_id:, status: "OPEN").select(:id)
      db[Sequel[:identity][:buyer_restrictions]].where(buyer_id:, lifted_at: nil).select(:id).union(waiting)
    end

    def under_way(db, wallets, payments)
      { "top_up_under_way" => db[Sequel[:wallet][:topups]].where(wallet_id: wallets, status: "PENDING"),
        "refund_under_way" => db[Sequel[:payments][:refunds]].where(payment_id: payments, status: "PENDING"),
        "dispute_open" => db[Sequel[:cases][:disputes]].where(payment_id: payments).exclude(status: DISPUTES_OVER) }
    end

    # Money in a savings pot is as much theirs as the rest.
    def balances(db, buyer_id, wallets)
      accounts = db[WALLETS].where(owner_id: buyer_id).select(:ledger_account_id)
                            .union(db[Sequel[:wallet][:pots]].where(wallet_id: wallets).select(:ledger_account_id))
      { "money_left" => db[Ledger::BALANCES].where(ledger_account_id: accounts).exclude(amount: 0),
        "money_owed" => db[Sequel[:wallet][:debts]].where(wallet_id: wallets).exclude(amount: 0) }
    end

    private_class_method :queries, :balances, :under_way, :stops
  end
end
