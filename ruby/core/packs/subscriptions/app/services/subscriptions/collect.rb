# frozen_string_literal: true

module Subscriptions
  # Pays for one period, in the caller's transaction: from the balance, or
  # from the card when that is the choice or the balance is too low.
  class Collect
    # A "no" that came before anything was charged.
    Refusal = Data.define(:code)

    def self.check_method!(method, card_id)
      raise InvalidRequest, "method must be one of #{METHODS.join(', ')}" unless METHODS.include?(method)
      raise InvalidRequest, "a card is required to pay by card" if method == "CARD" && card_id.nil?
    end

    # Fraud checks for a payment the buyer is about to make: a stolen card is
    # as good for a subscription as for anything else. Renewals are not
    # checked again. Before the transaction, like every check.
    def self.check(db, actor:, key:, plan:, buyer_id:, method:, card_id:)
      return Risk::Unchecked unless plan

      card = SavedPaymentMethods.find!(db, buyer_id:, id: card_id)["stripe_payment_method_id"] if method == "CARD"
      amount = Jwallet::Shared::Money.new(amount_minor: plan[:amount], currency: plan[:currency])
      Risk.check(operation: card ? "card_payment" : "wallet_payment", actor:, key:, card:, buyer_id:, amount:,
                 merchant_id: plan[:merchant_id])
    rescue SavedPaymentMethods::NotFound
      Risk::Unchecked # joining says so itself
    end

    def initialize(db)
      @db = db
    end

    # with_buyer: the buyer is here and pressed the button, which card networks
    # treat differently, and who gets an error instead of a Refusal.
    # Returns the card payment to run, nil when it is paid, or a Refusal.
    def call(record, with_buyer:, risk: Risk::Unchecked)
      row = record.row
      if row[:method] == "WALLET"
        wallet = Wallet.open_with_balance(@db, owner_id: row[:buyer_id], currency: record.charge[:currency])
        # Without a card behind it, trying is what gives a buyer the right error.
        if (with_buyer && row[:card_id].nil?) || wallet[:available].amount_minor >= record.charge[:amount]
          return from_wallet(record, wallet[:id], risk)
        end
        return Refusal.new(code: "insufficient_funds") if row[:card_id].nil?
      end
      from_card(record, with_buyer:, risk:)
    end

    private

    def from_wallet(record, wallet_id, risk)
      Payments.pay_with_wallet_within(@db, order_id: record.charge[:order_id], wallet_id:, risk:)
      nil
    rescue Wallet::InvalidRequest
      # Frozen or closed. Found before anything was written.
      raise if record.row[:card_id].nil? && record.status == "JOINING"

      Refusal.new(code: "wallet_unavailable")
    end

    def from_card(record, with_buyer:, risk:)
      buyer_id = record.row[:buyer_id]
      card = SavedPaymentMethods.find!(@db, buyer_id:, id: record.row[:card_id])
      record.wait!
      payer = { buyer_id:, payment_method_id: card["stripe_payment_method_id"], customer_id: card["stripe_customer_id"] }
      Payments::CardPayments.start_within(@db, order_id: record.charge[:order_id], risk:, **payer,
                                               recurring: with_buyer ? "SETUP" : "RENEWAL")
    rescue SavedPaymentMethods::NotFound
      raise Refused, "card_unusable" if with_buyer

      Refusal.new(code: "card_removed")
    end
  end
end
