# frozen_string_literal: true

require "securerandom"

module Topups
  # Creates a top-up and its card attempt. Moves no money: the wallet is
  # credited on capture (see Settlement).
  class Start
    OPERATION = "topups.start"
    # Final for the key: a card must not be charged after its owner was told no.
    REFUSALS = { Identity::LimitExceeded => %i[code message], **Risk::REFUSALS }.freeze

    def initialize(db)
      @db = db
    end

    def call(actor:, key:, wallet_id:, amount:, stripe_payment_method_id:)
      validate!(amount, stripe_payment_method_id)
      params = { wallet_id:, amount_minor: amount.amount_minor, currency: amount.currency, stripe_payment_method_id: }
      risk = Risk.check(operation: "top_up", actor:, key:, amount:, to_wallet_id: wallet_id, card: stripe_payment_method_id)
      result = Idempotency.settle(@db, actor:, operation: OPERATION, key:, params:, refusals: REFUSALS) do
        start(wallet_id, amount, stripe_payment_method_id) { risk.enforce!(@db) }
      end
      risk.record(result.dig("payment_attempt", "attempt_id"))
      result
    end

    private

    def start(wallet_id, amount, stripe_payment_method_id)
      wallet, = Wallet.lock_for_movement!(@db, [wallet_id], amount.currency)
      Wallet::Limits.check_topup!(@db, wallet, amount)
      yield
      stripe_customer_id = SavedPaymentMethods.customer_for(@db, buyer_id: wallet[:owner_id], stripe_payment_method_id:)
      attempt_id = Payments::CardPayments.insert_attempt!(
        @db, kind: "TOPUP", order_id: nil, wallet_id: wallet[:id], funding_plan_id: nil, amount: amount.amount_minor,
             currency: amount.currency, capture_method: "automatic", stripe_payment_method_id:, stripe_customer_id:,
             buyer_id: wallet[:owner_id]
      )
      topup_id = SecureRandom.uuid
      @db[TABLE].insert(id: topup_id, wallet_id: wallet[:id], payment_attempt_id: attempt_id, amount: amount.amount_minor,
                        currency: amount.currency)
      {
        "topup" => Topups.to_h(Topups.find!(@db, topup_id)),
        "payment_attempt" => {
          "attempt_id" => attempt_id, "kind" => "topup", "order_id" => nil, "amount_minor" => amount.amount_minor,
          "currency" => amount.currency,
          "capture_method" => "automatic", "stripe_payment_method_id" => stripe_payment_method_id,
          "stripe_customer_id" => stripe_customer_id, "created_at" => Time.now.utc.iso8601
        }
      }
    end

    def validate!(amount, stripe_payment_method_id)
      minimum = Payments::CardPayments::MINIMUM
      raise InvalidRequest, "a top-up must be at least #{minimum} minor units" if amount.amount_minor < minimum
      raise InvalidRequest, "a top-up may add at most #{MAX_AMOUNT_MINOR} minor units" if amount.amount_minor > MAX_AMOUNT_MINOR
      raise InvalidRequest, "stripe_payment_method_id is required" if stripe_payment_method_id.to_s.empty?
    end
  end
end
