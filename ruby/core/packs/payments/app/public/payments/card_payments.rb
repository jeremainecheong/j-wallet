# frozen_string_literal: true

require "json"
require "securerandom"

module Payments
  # Card payments through Stripe. Core never calls Stripe: the payment
  # workflow does, and reports every PaymentIntent it sees back here. Core owns
  # the attempt's state, the ledger and the order.
  #
  # One attempt is one Stripe PaymentIntent, and the attempt id is the prefix
  # of every Stripe idempotency key used for it. A lost Stripe response makes
  # the attempt UNKNOWN; it is resolved by looking the PaymentIntent up or by
  # its webhook, never by starting another attempt, so a card is charged at
  # most once per order.
  #
  # States only move forward, so duplicate, late or out-of-order reports
  # (API response, lookup and webhook for the same PaymentIntent) are no-ops.
  module CardPayments
    ATTEMPTS = Sequel[:payments][:payment_attempts]
    STRIPE_EVENTS = Sequel[:integration][:stripe_events]

    STATUSES = %w[PENDING REQUIRES_ACTION PROCESSING AUTHORIZED CAPTURE_REQUESTED CANCEL_REQUESTED CAPTURED DECLINED
                  FAILED CANCELED UNKNOWN].freeze
    TERMINAL = %w[CAPTURED DECLINED FAILED CANCELED].freeze
    SOURCES = %w[api lookup webhook].freeze
    # The least Stripe charges to a card, in minor units ($0.50). edge_api's
    # Checkout::CARD_MINIMUM says the same to buyers.
    MINIMUM = 50

    class NotFound < StandardError; end
    # The request does not fit the attempt's state, for example capturing an
    # attempt that was never authorized.
    class InvalidState < StandardError; end
    # A PaymentIntent that does not belong to the attempt it was reported for.
    class Mismatch < StandardError; end

    @settlements = {}

    # Final for the key: a card must not be charged after its owner was told no.
    START_REFUSALS = { Orders::NotPayable => %i[message], Rewards::Changed => %i[message], **Risk::REFUSALS }.freeze

    module_function

    # Starts paying a CREATED order by card, once per idempotency key. The
    # order becomes APPROVED, so no other payment can start until this one
    # ends. The caller then starts PaymentWorkflow for the returned attempt.
    #
    # Someone without an account may pay: buyer_id stays nil, and the receipt
    # goes to receipt_email if they gave one. expected is the price they agreed to.
    # reward is how much of the buyer's credit at this shop to use: the card
    # is charged the rest.
    def start(db, actor:, key:, order_id:, payment_method_id:, customer_id: nil, buyer_id: nil, receipt_email: nil,
              expected: nil, reward: 0)
      raise InvalidState, "stripe_payment_method_id is required" if payment_method_id.to_s.empty?
      raise ArgumentError, "buyer_id must be a UUID" if buyer_id && !Jwallet::Shared::Ids.uuid?(buyer_id)

      if receipt_email && !Jwallet::Mailer::Queue.address?(receipt_email)
        raise ArgumentError, "receipt_email is not an email address"
      end

      params = { order_id:, payment_method_id:, customer_id: }
      params[:reward] = reward unless reward.zero?
      risk = Risk.check(operation: "card_payment", actor:, key:, order_id:, buyer_id:, card: payment_method_id)
      result = Idempotency.settle(db, actor:, operation: "payments.card.start", key:, params:, refusals: START_REFUSALS) do
        start_within(db, order_id:, payment_method_id:, customer_id:, buyer_id:, receipt_email:, expected:, risk:, reward:)
      end
      risk.record(result["attempt_id"])
      result
    end

    # The same in the caller's transaction and under its key, for packs that
    # take payments of their own. recurring is "SETUP" when the buyer is here
    # and agrees to later payments, "RENEWAL" for one of those. risk is what
    # Risk.check said before the transaction, when the buyer is here.
    def start_within(db, order_id:, payment_method_id:, customer_id: nil, buyer_id: nil, receipt_email: nil, recurring: nil,
                     expected: nil, risk: Risk::Unchecked, reward: 0)
      Jwallet::Shared::Db.require_transaction!(db)
      order = Orders.lock_for_payment!(db, order_id, expected:) { buyer_id }
      amount = Orders.due(order) - reward
      raise Orders::NotPayable, "a card payment must be at least #{MINIMUM} minor units" if amount < MINIMUM

      Merchants.lock_payable!(db, order[:merchant_id])
      risk.enforce!(db, order_id: order[:id], **order.slice(:amount, :currency, :merchant_id))
      risk.review!(db)
      hold_reward!(db, order, buyer_id, reward) unless reward.zero?
      attempt_id = insert_attempt!(db, kind: "ORDER", order_id: order[:id], amount:, reward:,
                                       currency: order[:currency],
                                       capture_method: order[:intent] == "AUTHORIZE" ? "manual" : "automatic",
                                       stripe_payment_method_id: payment_method_id, stripe_customer_id: customer_id,
                                       buyer_id:, receipt_email:, recurring:)
      Orders.approve!(db, order[:id])
      to_h(find_row!(db, attempt_id))
    end

    # Applies a PaymentIntent (Stripe's JSON as a Hash or String) reported by
    # the workflow from an API response, a lookup or a webhook. Returns the
    # attempt.
    def apply_payment_intent(db, attempt_id:, payment_intent:, source:)
      raise ArgumentError, "source must be one of #{SOURCES.join(', ')}" unless SOURCES.include?(source)

      intent = payment_intent.is_a?(String) ? JSON.parse(payment_intent) : payment_intent
      Jwallet::Shared::Db.transaction(db) { StateMachine.new(db).apply(lock!(db, attempt_id), intent, source:) }
    end

    # Records that a Stripe call for the attempt timed out or failed without
    # an answer. Returns the attempt; a no-op once the attempt has ended.
    def mark_unknown(db, attempt_id:, reason:)
      Jwallet::Shared::Db.transaction(db) { StateMachine.new(db).mark_unknown(lock!(db, attempt_id), reason.to_s) }
    end

    # Ends an attempt that Stripe rejected before creating a PaymentIntent
    # (for example an invalid or detached payment method), so there is no
    # PaymentIntent to apply. Only for attempts Stripe has never seen.
    def fail(db, attempt_id:, code:, message:)
      Jwallet::Shared::Db.transaction(db) { StateMachine.new(db).fail(lock!(db, attempt_id), code.to_s, message.to_s) }
    end

    # Asks to capture an AUTHORIZE order's authorization, once per key. The
    # caller then signals the attempt's workflow to capture.
    def request_capture(db, actor:, key:, order_id:)
      request(db, actor:, key:, order_id:, operation: "payments.card.capture", to: "CAPTURE_REQUESTED")
    end

    # Asks to release an AUTHORIZE order's authorization (void), once per key.
    # The caller then signals the attempt's workflow to cancel.
    def request_void(db, actor:, key:, order_id:)
      request(db, actor:, key:, order_id:, operation: "payments.card.void", to: "CANCEL_REQUESTED")
    end

    # Applies a stored Stripe webhook event. payment_intent.* events for a
    # known attempt are applied and marked applied; anything else is left for
    # its owner. Returns the attempt, or nil when the event is not ours.
    def apply_stripe_event(db, stripe_event_id:)
      Jwallet::Shared::Db.transaction(db) do
        event = db[STRIPE_EVENTS].where(stripe_event_id:).for_update.first or
          raise NotFound, "stripe event #{stripe_event_id} not found"
        next unless event[:type].start_with?("payment_intent.")

        intent = JSON.parse(event[:payload]).dig("data", "object")
        attempt_id = attempt_id_for(db, intent)
        next unless attempt_id

        attempt = StateMachine.new(db).apply(lock!(db, attempt_id), intent, source: "webhook")
        db[STRIPE_EVENTS].where(stripe_event_id:, applied_at: nil).update(applied_at: Sequel::CURRENT_TIMESTAMP)
        attempt
      end
    end

    def find(db, attempt_id) = to_h(find_row!(db, attempt_id))

    # The latest attempt for an order, or nil.
    def latest_for_order(db, order_id)
      return unless Jwallet::Shared::Ids.uuid?(order_id)

      row = db[ATTEMPTS].where(order_id:).reverse(:created_at).first
      row && to_h(row)
    end

    # The card payment recorded for a PaymentIntent, or nil. Read only.
    def card_payment_for_intent(db, payment_intent_id)
      row = db[Payments::TABLE].where(method: "CARD", stripe_payment_intent_id: payment_intent_id.to_s).first or return
      {
        "payment_id" => row[:id], "payment_attempt_id" => row[:payment_attempt_id], "order_id" => row[:order_id],
        "merchant_id" => Orders.find!(db, row[:order_id])[:merchant_id], "amount_minor" => row[:amount],
        "fee_minor" => row[:fee], "currency" => row[:currency], "stripe_charge_id" => row[:stripe_charge_id]
      }
    end

    # Stripe took a payment back for good: a dispute lost, which is also how a
    # bank payment that bounces after it arrived is reported. Tells whoever
    # started the payment, in the caller's transaction. Returns whether
    # anybody was told.
    def charged_back(db, payment_intent_id:, amount_minor:, reason:)
      Jwallet::Shared::Db.require_transaction!(db)
      attempt = db[ATTEMPTS].where(stripe_payment_intent_id: payment_intent_id.to_s).first or return false
      handler = settlement_for(attempt)
      return false unless handler.respond_to?(:charged_back)

      handler.charged_back(db, attempt, amount_minor:, reason:)
      true
    end

    # Inserts an attempt in the caller's transaction and returns its id. For
    # packs that start card payments of their own (top-ups, split funding),
    # which also register a settlement for them.
    def insert_attempt!(db, kind:, amount:, currency:, capture_method:, stripe_payment_method_id:, order_id: nil,
                        wallet_id: nil, funding_plan_id: nil, stripe_customer_id: nil, buyer_id: nil, receipt_email: nil,
                        method: "CARD", recurring: nil, reward: 0)
      Jwallet::Shared::Db.require_transaction!(db)
      attempt_id = Jwallet::Shared::Ids.fresh
      db[ATTEMPTS].insert(id: attempt_id, kind:, method:, order_id:, wallet_id:, funding_plan_id:, capture_method:, amount:,
                          currency:, stripe_payment_method_id:, stripe_customer_id:, buyer_id:, receipt_email:, recurring:,
                          reward_amount: reward)
      attempt_id
    rescue Sequel::UniqueConstraintViolation
      raise Orders::NotPayable, "order #{order_id} already has a card payment in progress"
    end

    # Kept for this attempt until it settles (CardCapture).
    def hold_reward!(db, order, buyer_id, reward)
      raise Rewards::InvalidRequest, "a reward cannot be negative" if reward.negative?
      raise Rewards::InvalidRequest, "a reward needs a signed-in buyer" unless buyer_id
      raise Rewards::InvalidRequest, "a reward can only pay for an order charged at once" unless order[:intent] == "CAPTURE"
      raise Rewards::InvalidRequest, "a reward cannot buy prepaid money" if order[:prepaid_kind]

      Rewards.hold!(db, merchant_id: order[:merchant_id], buyer_id:, currency: order[:currency], amount: reward)
    end

    # Registers how attempts started by another pack settle. name is
    # "funding_plan" (attempts with a funding_plan_id) or "topup" (kind
    # TOPUP). The handler gets captured(db, attempt_row, capture) and
    # failed(db, attempt_row), inside core's transaction, once per attempt,
    # and if it has them, processing(db, attempt_row) when a bank payment is
    # on its way and charged_back (above).
    def register_settlement(name, handler)
      @settlements[name.to_s] = handler
    end

    def settlement_for(attempt)
      name = if attempt[:funding_plan_id] then "funding_plan"
             elsif attempt[:kind] == "TOPUP" then "topup"
             else "order"
             end
      return CardCapture if name == "order"

      @settlements.fetch(name) { raise InvalidState, "no settlement registered for #{name} attempts" }
    end

    def to_h(row)
      {
        "attempt_id" => row[:id], "kind" => row[:kind], "order_id" => row[:order_id], "wallet_id" => row[:wallet_id],
        "status" => row[:status], "payment_intent_id" => row[:stripe_payment_intent_id],
        "client_secret" => row[:client_secret], "amount_minor" => row[:amount], "currency" => row[:currency],
        "capture_method" => row[:capture_method], "stripe_payment_method_id" => row[:stripe_payment_method_id],
        "stripe_customer_id" => row[:stripe_customer_id], "failure_code" => row[:failure_code],
        "failure_message" => row[:failure_message], "buyer_id" => row[:buyer_id],
        "created_at" => row[:created_at]&.utc&.iso8601,
        "payment_type" => row[:method] == "BANK" ? "us_bank_account" : "card", "recurring" => row[:recurring],
        "reward_minor" => row[:reward_amount]
      }
    end

    def find_row!(db, attempt_id)
      raise NotFound, "payment attempt #{attempt_id} not found" unless Jwallet::Shared::Ids.uuid?(attempt_id)

      db[ATTEMPTS].where(id: attempt_id).first or raise NotFound, "payment attempt #{attempt_id} not found"
    end

    # Locks the attempt row: every change to an attempt is serialized on it.
    def lock!(db, attempt_id)
      raise NotFound, "payment attempt #{attempt_id} not found" unless Jwallet::Shared::Ids.uuid?(attempt_id)

      db[ATTEMPTS].where(id: attempt_id).for_update.first or raise NotFound, "payment attempt #{attempt_id} not found"
    end

    def request(db, actor:, key:, order_id:, operation:, to:)
      Jwallet::Shared::Db.transaction(db) do
        Idempotency.run(db, actor:, operation:, key:, params: { order_id: }) do
          Orders.find!(db, order_id)
          attempt_id = db[ATTEMPTS].where(order_id:, status: "AUTHORIZED").get(:id) or
            raise InvalidState, "order #{order_id} has no authorized card payment"
          StateMachine.new(db).request(lock!(db, attempt_id), to)
        end
      end
    end

    def attempt_id_for(db, intent)
      id = intent.dig("metadata", "jwallet_attempt_id")
      return id if Jwallet::Shared::Ids.uuid?(id) && !db[ATTEMPTS].where(id:).empty?

      db[ATTEMPTS].where(stripe_payment_intent_id: intent["id"].to_s).get(:id)
    end
    private_class_method :find_row!, :lock!, :request, :attempt_id_for, :hold_reward!
  end
end
