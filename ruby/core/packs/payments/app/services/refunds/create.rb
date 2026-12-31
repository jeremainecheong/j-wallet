# frozen_string_literal: true

require "securerandom"

module Refunds
  # Creates a refund in one transaction: the refund row, its journal and the
  # outbox events.
  #
  # Two refunds of one payment serialize on the payment row (FOR UPDATE), so
  # each sees the other's committed amount and the total can never exceed
  # what was captured. Locks follow core's fixed order: payment (exclusive)
  # -> wallets (shared) -> reward member (exclusive) -> credits (exclusive) -> ledger balances
  # (exclusive, by ledger account id).
  class Create
    OPERATION = "payments.refund"
    ORDER_OPERATION = "payments.refund_order"
    # Final for the key: a merchant told no may refund another way.
    REFUSALS = { NotRefundable => %i[message], Disputed => %i[message] }.freeze

    KINDS = { "CARD" => "card_refund_requested", "WALLET" => "wallet_refund", "REWARD" => "refund_to_reward" }.freeze

    def initialize(db, dispute_check: nil)
      @db = db
      @dispute_check = dispute_check
    end

    def call(actor:, key:, payment_id:, amount:, reason:)
      validate!(amount, reason)
      params = { payment_id:, amount_minor: amount&.amount_minor, currency: amount&.currency, reason: }
      Idempotency.settle(@db, actor:, operation: OPERATION, key:, params:, refusals: REFUSALS) do
        payment = Payments.lock_for_refund!(@db, payment_id)
        refund(payment, amount, reason).tap { overtake_review([payment]) }
      end
    end

    def for_order(actor:, key:, order_id:, amount:, reason:)
      validate!(amount, reason)
      params = { order_id:, amount_minor: amount&.amount_minor, currency: amount&.currency, reason: }
      settled = Idempotency.settle(@db, actor:, operation: ORDER_OPERATION, key:, params:, refusals: REFUSALS) do
        payments = Payments.lock_order_for_refund!(@db, order_id)
        { "refunds" => refund_order(payments, order_id, amount, reason).tap { overtake_review(payments) } }
      end
      settled.fetch("refunds")
    end

    # Everything that is left of an order, in the caller's transaction, for
    # callers with their own way of doing it only once.
    def rest_of_order(order_id:, reason:)
      Jwallet::Shared::Db.require_transaction!(@db)
      validate!(nil, reason)
      refund_order(Payments.lock_order_for_refund!(@db, order_id), order_id, nil, reason)
    end

    private

    def refund_order(payments, order_id, amount, reason)
      raise NotRefundable, "order #{order_id} has no captured payment" if payments.empty?

      check_disputes!(payments)

      currency = payments.first[:currency]
      if amount && amount.currency != currency
        raise InvalidRequest, "refund currency #{amount.currency} does not match order currency #{currency}"
      end

      left = payments.to_h { [it[:id], Refunds.remaining(@db, it)] }
      raise NotRefundable, "order #{order_id} is fully refunded" unless left.values.sum.positive?

      total = unspent(payments.first, left.values.sum)

      value = amount ? amount.amount_minor : total
      raise NotRefundable, "refund of #{value} exceeds the #{total} remaining on order #{order_id}" if value > total

      payments.filter_map do |payment|
        share = [value, left[payment[:id]]].min
        next unless share.positive?

        value -= share
        record(payment, share, reason.to_s)
      end
    end

    # Once the buyer has everything back, nothing is left to look into.
    def overtake_review(payments)
      order_id = payments.first[:order_id]
      paid = @db.from(Payments::CAPTURED).where(order_id:, status: "SUCCEEDED").all
      return unless paid.all? { Refunds.remaining(@db, it).zero? }

      Payments::KeptBack.overtaken(@db, order_id, "Refunded in full")
    end

    def check_disputes!(payments)
      message = @dispute_check&.call(payments.map { it[:id] })
      raise Disputed, message if message
    end

    def validate!(amount, reason)
      raise InvalidRequest, "amount must be positive" if amount && !amount.positive?
      raise InvalidRequest, "reason must be at most #{REASON_MAX} characters" if reason.to_s.length > REASON_MAX
    end

    def refund(payment, amount, reason)
      currency = payment[:currency]
      if amount && amount.currency != currency
        raise InvalidRequest, "refund currency #{amount.currency} does not match payment currency #{currency}"
      end

      check_disputes!([payment])
      remaining = Refunds.remaining(@db, payment)
      raise NotRefundable, "payment #{payment[:id]} is fully refunded" unless remaining.positive?

      remaining = unspent(payment, remaining)
      value = amount ? amount.amount_minor : remaining
      raise NotRefundable, "refund of #{value} exceeds the #{remaining} remaining on payment #{payment[:id]}" if value > remaining

      record(payment, value, reason.to_s)
    end

    # Prepaid money that was spent already cannot be refunded as well.
    def unspent(payment, remaining)
      return remaining unless payment[:prepaid_kind]

      left = [remaining, Prepaid.sale(@db, payment[:order_id]).refundable].min
      raise NotRefundable, "the prepaid money bought with order #{payment[:order_id]} has been spent" unless left.positive?

      left
    end

    def record(payment, value, reason)
      return return_prepaid(payment, value, reason) if payment[:method] == "PREPAID"

      refund_id = Jwallet::Shared::Ids.fresh
      card = payment[:method] == "CARD"
      reward = Refunds.reward_share(@db, payment, value)
      wallet = Wallet.lock_for_movement!(@db, [payment[:wallet_id]], payment[:currency]).first if payment[:wallet_id]
      rewards = Rewards.return!(@db, payment[:order_id])
      journal_id = Ledger.post(@db, kind: KINDS.fetch(payment[:method]), reference_type: "payments.refund",
                                    reference_id: refund_id, currency: payment[:currency],
                                    entries: entries(payment, value, reward, wallet))
      cut = payment[:prepaid_kind] ? Prepaid.sale(@db, payment[:order_id]).refund!(value, refund_id:) : 0
      insert(payment, refund_id, value, reason:, journal_id:, done: !card, reward_amount: reward, prepaid_cut: cut)
      rewards&.settle!(refund_id:, money: value - reward, reward:)
      announce(payment, refund_id, value, reward)
    end

    # Back onto the credits that paid.
    def return_prepaid(payment, value, reason)
      refund_id = Jwallet::Shared::Ids.fresh
      merchant_id, currency = payment.values_at(:merchant_id, :currency)
      rewards = Rewards.return!(@db, payment[:order_id])
      journal_id = Ledger.post(@db, kind: "prepaid_refund", reference_type: "payments.refund", reference_id: refund_id, currency:,
                                    entries: [[Funds.merchant_pending_account(@db, merchant_id, currency), -value],
                                              [Prepaid.account(@db, merchant_id, currency), value]])
      insert(payment, refund_id, value, reason:, journal_id:, done: true)
      rewards&.settle!(refund_id:, money: value, reward: 0)
      Prepaid.give_back!(@db, payment[:order_id], value)
      announce(payment, refund_id, value, 0)
    end

    def insert(payment, id, amount, done:, **more)
      @db[TABLE].insert(id:, payment_id: payment[:id], **payment.slice(:order_id, :merchant_id, :currency), amount:,
                        status: done ? "SUCCEEDED" : "PENDING", completed_at: done ? Sequel::CURRENT_TIMESTAMP : nil, **more)
    end

    # The merchant gives back the refunded amount: to the buyer's wallet at
    # once (a reward's part to their credit at the shop), or to
    # refund_in_transit until Stripe confirms a card refund.
    def entries(payment, value, reward, wallet)
      merchant_id, currency = payment.values_at(:merchant_id, :currency)
      destination = wallet ? wallet[:ledger_account_id] : Ledger.platform_account(@db, "refund_in_transit", currency)
      entries = [[Funds.merchant_pending_account(@db, merchant_id, currency), -value], [destination, value - reward]]
      entries << [Rewards.account(@db, merchant_id, currency), reward] if reward.positive?
      entries.reject { |_, amount| amount.zero? }
    end

    # Returns the refund as the caller sees it.
    def announce(payment, refund_id, value, reward)
      payload = { refund_id:, payment_id: payment[:id], order_id: payment[:order_id], merchant_id: payment[:merchant_id],
                  method: payment[:method], amount_minor: value, currency: payment[:currency] }
      payload[:reward_minor] = reward if reward.positive?
      if payment[:method] == "CARD"
        payload[:stripe_payment_intent_id] = payment[:stripe_payment_intent_id]
        event = "refund.requested"
      else
        event = "refund.succeeded"
      end
      Jwallet::Shared::Outbox.append(@db, topic: EVENTS_TOPIC, partition_key: payment[:order_id], event_type: event, payload:)
      Refunds.to_h(@db[TABLE].where(id: refund_id).first)
    end
  end
end
