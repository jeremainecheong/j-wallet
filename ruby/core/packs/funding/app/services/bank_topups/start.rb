# frozen_string_literal: true

require "securerandom"

module BankTopups
  # Creates a bank top-up and its payment attempt, in the caller's
  # transaction. Moves no money: that waits for Stripe to accept the debit.
  class Start
    def initialize(db)
      @db = db
    end

    def call(wallet_id:, bank_account_id:, amount:, auto: false)
      validate!(amount)
      wallet, = Wallet.lock_for_movement!(@db, [wallet_id], amount.currency)
      account = BankAccounts.find!(@db, buyer_id: wallet[:owner_id], id: bank_account_id)
      Policy.new(@db, wallet).check_usable!(account)
      check_open!(wallet)
      Wallet::Limits.check_topup!(@db, wallet, amount)
      yield if block_given?
      insert(wallet, account, amount, auto)
    end

    private

    def insert(wallet, account, amount, auto)
      stripe_customer_id = BuyerAccounts.find_row!(@db, wallet[:owner_id])[:stripe_customer_id]
      attempt_id = Payments::CardPayments.insert_attempt!(
        @db, kind: "TOPUP", method: "BANK", wallet_id: wallet[:id], amount: amount.amount_minor, currency: amount.currency,
             capture_method: "automatic", stripe_payment_method_id: account[:stripe_payment_method_id], stripe_customer_id:,
             buyer_id: wallet[:owner_id]
      )
      id = SecureRandom.uuid
      @db[TABLE].insert(id:, wallet_id: wallet[:id], payment_attempt_id: attempt_id, amount: amount.amount_minor,
                        currency: amount.currency, method: "BANK", bank_account_id: account[:id], auto:)
      { "topup" => Topups.to_h(Topups.find!(@db, id)),
        "payment_attempt" => {
          "attempt_id" => attempt_id, "kind" => "topup", "order_id" => nil, "amount_minor" => amount.amount_minor,
          "currency" => amount.currency, "capture_method" => "automatic", "payment_type" => "us_bank_account",
          "stripe_payment_method_id" => account[:stripe_payment_method_id], "stripe_customer_id" => stripe_customer_id,
          "created_at" => Time.now.utc.iso8601
        } }
    end

    def check_open!(wallet)
      return if @db[TABLE].where(wallet_id: wallet[:id], method: "BANK", status: "PENDING").count < MAX_OPEN

      raise Identity::LimitExceeded.new("too_many_bank_topups",
                                        "#{MAX_OPEN} bank top-ups are already on their way. Try again when one arrives")
    end

    def validate!(amount)
      raise Topups::InvalidRequest, "a bank top-up must be at least $1" if amount.amount_minor < MIN_AMOUNT_MINOR
      raise Topups::InvalidRequest, "bank top-ups are in US dollars" unless amount.currency == "USD"
      return unless amount.amount_minor > Topups::MAX_AMOUNT_MINOR

      raise Topups::InvalidRequest, "a top-up may add at most #{Topups::MAX_AMOUNT_MINOR} minor units"
    end
  end
end
