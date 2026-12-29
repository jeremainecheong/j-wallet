# frozen_string_literal: true

require "time"

module Jwallet
  module Mailer
    # Turns an outbox event into the emails it calls for. The event only says
    # which record changed; names, cards and addresses are read here. Emails
    # are keyed by that record, so an event read twice queues nothing new.
    class Notifications
      # A consumer that starts late, or replays the topic, must not mail
      # people about last month.
      MAX_AGE = 24 * 60 * 60

      HANDLERS = {
        "order.completed" => :receipt,
        "refund.succeeded" => :refund,
        "wallet.topped_up" => :top_up,
        "wallet.topup_returned" => :top_up_returned,
        "wallet.transfer.completed" => :transfer,
        "payout.paid" => :payout_paid,
        "payout.failed" => :payout_failed,
        "dispute.created" => :dispute_opened,
        "dispute.closed" => :dispute_closed,
        "billing.invoice_paid" => :invoice_paid,
        "billing.payment_failed" => :billing_failed
      }.freeze

      # How an order was paid: one row, or two for a wallet and card split.
      # The buyer is whoever owns the wallet, or started the card payment; a
      # guest has no account, only the address they left for the receipt.
      PAYMENT_LEGS = <<~SQL
        SELECT p.id, p.method, p.amount, c.brand, c.last4, COALESCE(w.owner_id, a.buyer_id) AS buyer_id, a.receipt_email
          FROM payments.payments p
          LEFT JOIN payments.payment_attempts a ON a.id = p.payment_attempt_id
          LEFT JOIN wallet.wallets w ON w.id = p.wallet_id
          LEFT JOIN identity.saved_payment_methods c ON c.stripe_payment_method_id = a.stripe_payment_method_id
         WHERE p.order_id = ? AND p.status = 'SUCCEEDED'
         ORDER BY p.method DESC
      SQL

      def initialize(db, clock: -> { Time.now })
        @db = db
        @clock = clock
      end

      # event: the outbox row as published, {"event_type", "payload", "created_at"}.
      # Returns how many emails were queued.
      def call(event)
        handler = HANDLERS[event["event_type"]]
        return 0 unless handler

        at = Time.parse(event.fetch("created_at").to_s)
        return 0 if @clock.call - at > MAX_AGE

        payload = event.fetch("payload")
        payload = JSON.parse(payload) if payload.is_a?(String)
        Jwallet::Shared::Db.transaction(@db) { Array(send(handler, payload, at.utc.iso8601)).compact.size }
      end

      private

      def receipt(payload, _at)
        order = order(payload.fetch("order").fetch("id"))
        legs = payment_legs(order[:id])
        to_payer(legs, "receipt", "receipt/#{order[:id]}",
                 merchant: order[:merchant], merchant_reference: order[:merchant_reference], order_id: order[:id],
                 amount_minor: order[:amount], currency: order[:currency], paid_at: order[:completed_at].utc.iso8601,
                 payments: legs.map { { method: it[:method], amount_minor: it[:amount], brand: it[:brand], last4: it[:last4] } })
      end

      def refund(payload, at)
        order = order(payload.fetch("order_id"))
        leg = payment_legs(order[:id]).find { it[:id] == payload["payment_id"] }
        return unless leg

        to_payer([leg], "refund", "refund/#{payload.fetch('refund_id')}",
                 merchant: order[:merchant], order_id: order[:id], method: leg[:method], brand: leg[:brand],
                 last4: leg[:last4], refunded_at: at, **amount(payload))
      end

      def top_up(payload, at)
        to_buyer(wallet_owner(payload.fetch("wallet_id")), "top_up", "top_up/#{payload.fetch('topup_id')}",
                 at:, **top_up_source(payload), **amount(payload))
      end

      def top_up_returned(payload, at)
        to_buyer(wallet_owner(payload.fetch("wallet_id")), "top_up_returned", "top_up_returned/#{payload.fetch('topup_id')}",
                 at:, return_code: payload["return_code"], owed_minor: payload["owed_minor"], **top_up_source(payload),
                 **amount(payload))
      end

      # The card or bank account the money came from.
      def top_up_source(payload)
        banks = @db[Sequel[:wallet][:topups]].join(Sequel[:identity][:bank_accounts], id: :bank_account_id)
        bank = banks.where(Sequel[:topups][:id] => payload.fetch("topup_id")).select(:bank_name, :last4).first
        return bank if bank

        @db[Sequel[:payments][:payment_attempts].as(:a)]
          .left_join(Sequel[:identity][:saved_payment_methods].as(:c),
                     { stripe_payment_method_id: Sequel[:a][:stripe_payment_method_id] })
          .where(Sequel[:a][:id] => payload["payment_attempt_id"]).select(Sequel[:c][:brand], Sequel[:c][:last4]).first.to_h
      end

      def transfer(payload, at)
        from, to = %w[from_wallet_id to_wallet_id].map { wallet_owner(payload.fetch(it)) }
        from_email, to_email = [from, to].map { Contacts.buyer_email(@db, it) || "A sandbox guest" }
        id = payload.fetch("transfer_id")
        [to_buyer(from, "money_sent", "money_sent/#{id}", at:, counterparty: to_email, **amount(payload)),
         to_buyer(to, "money_received", "money_received/#{id}", at:, counterparty: from_email, **amount(payload))]
      end

      def payout_paid(payload, at)
        to_merchant(payload, "payout_paid", payload.fetch("payout_id"), payout_id: payload["payout_id"], at:)
      end

      def payout_failed(payload, _at)
        to_merchant(payload, "payout_failed", payload.fetch("payout_id"), payout_id: payload["payout_id"])
      end

      def dispute_opened(payload, _at)
        to_merchant(payload, "dispute_opened", payload.fetch("dispute_id"), dispute_id: payload["dispute_id"],
                                                                            reason: payload["reason"],
                                                                            evidence_due_by: payload["evidence_due_by"])
      end

      def dispute_closed(payload, _at)
        to_merchant(payload, "dispute_closed", payload.fetch("dispute_id"), dispute_id: payload["dispute_id"],
                                                                            disposition: payload["disposition"])
      end

      # What the shop pays us. The account may cover a test and a live
      # merchant; one of them stands for it.
      def invoice_paid(payload, at)
        to_merchant({ **payload, "merchant_id" => payload.fetch("billing_merchant_id") }, "invoice_paid",
                    payload.fetch("invoice_id"), number: payload["number"], description: payload["description"], at:)
      end

      def billing_failed(payload, _at)
        merchant_id = payload.fetch("billing_merchant_id")
        Contacts.merchant_emails(@db, merchant_id).map do |email|
          key = "billing_failed/#{payload.fetch('account_id')}/#{payload.fetch('period_start')}/#{email}"
          Queue.enqueue(@db, template: "billing_failed", to: email, dedupe_key: key, owner: "merchant:#{merchant_id}",
                             data: { plan: payload.fetch("plan_name") })
        end
      end

      def to_payer(legs, template, dedupe_key, **data)
        buyer_id = legs.filter_map { it[:buyer_id] }.first
        return to_buyer(buyer_id, template, dedupe_key, **data) if buyer_id

        email = legs.filter_map { it[:receipt_email] }.first or return
        Queue.enqueue(@db, template:, to: email, dedupe_key:, data: { **data, guest: true })
      end

      def to_buyer(buyer_id, template, dedupe_key, **data)
        email = Contacts.buyer_email(@db, buyer_id) or return
        Queue.enqueue(@db, template:, to: email, dedupe_key:, owner: "buyer:#{buyer_id}", data:)
      end

      # One email per contact, each with its own key.
      def to_merchant(payload, template, record_id, **data)
        merchant_id = payload.fetch("merchant_id")
        merchant = @db[Sequel[:onboarding][:merchants]].where(id: merchant_id).get(:name)
        Contacts.merchant_emails(@db, merchant_id).map do |email|
          Queue.enqueue(@db, template:, to: email, dedupe_key: "#{template}/#{record_id}/#{email}",
                             owner: "merchant:#{merchant_id}", data: { merchant:, **amount(payload), **data })
        end
      end

      def amount(payload) = { amount_minor: payload.fetch("amount_minor"), currency: payload.fetch("currency") }

      def wallet_owner(wallet_id) = @db[Sequel[:wallet][:wallets]].where(id: wallet_id).get(:owner_id)

      def order(id)
        @db[Sequel[:orders][:orders].as(:o)].join(Sequel[:onboarding][:merchants].as(:m), { id: Sequel[:o][:merchant_id] })
                                            .where(Sequel[:o][:id] => id)
                                            .select(Sequel[:o][:id], :amount, :currency, :merchant_reference, :completed_at,
                                                    Sequel[:m][:name].as(:merchant)).first!
      end

      def payment_legs(order_id) = @db.fetch(PAYMENT_LEGS, order_id).all
    end
  end
end
