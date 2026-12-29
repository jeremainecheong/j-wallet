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
        "wallet.request.created" => :money_requested,
        "wallet.request.reminded" => :request_reminder,
        "wallet.request.declined" => :request_declined,
        "wallet.pot.goal_reached" => :pot_goal,
        "payout.paid" => :payout_paid,
        "payout.failed" => :payout_failed,
        "payout.updated" => :payout_slower,
        "merchant.payout_account_updated" => :payout_account_changed,
        "dispute.created" => :dispute_opened,
        "dispute.closed" => :dispute_closed,
        "billing.invoice_paid" => :invoice_paid,
        "billing.payment_failed" => :billing_failed
      }.freeze

      # How an order was paid: one row, or two for a wallet and card split.
      # The buyer is whoever owns the wallet, or started the card payment; a
      # guest has no account, only the address they left for the receipt.
      PAYMENT_LEGS = <<~SQL
        SELECT p.id, p.method, p.amount - p.reward_amount AS amount, p.reward_amount, c.brand, c.last4, COALESCE(w.owner_id, a.buyer_id) AS buyer_id,
               a.receipt_email
          FROM payments.payments p
          LEFT JOIN payments.payment_attempts a ON a.id = p.payment_attempt_id
          LEFT JOIN wallet.wallets w ON w.id = p.wallet_id
          LEFT JOIN identity.saved_payment_methods c ON c.stripe_payment_method_id = a.stripe_payment_method_id
         WHERE p.order_id = ? AND p.status = 'SUCCEEDED'
         ORDER BY p.method DESC
      SQL

      # A money request with who asked, what for, and whether the person asked
      # has an account or has blocked the asker.
      REQUEST = <<~SQL
        SELECT r.id, r.requester_id, r.payer_email, r.amount AS amount_minor, r.currency, r.status, r.expires_at, a.note,
               a.merchant_name AS merchant, asker.email AS requester, payer.buyer_id AS payer_id, x.email IS NOT NULL AS blocked
          FROM wallet.money_requests r
          JOIN wallet.asks a ON a.id = r.ask_id
          JOIN identity.buyer_accounts asker ON asker.buyer_id = r.requester_id
          LEFT JOIN identity.buyer_accounts payer ON payer.email = r.payer_email
          LEFT JOIN wallet.request_blocks x ON x.email = r.payer_email AND x.requester_id = r.requester_id
      SQL

      # What a transfer paid for, when it paid a request: the note, and how
      # many of the people asked have paid by now.
      PAID_REQUEST = <<~SQL
        SELECT COALESCE(NULLIF(a.note, ''), a.merchant_name) AS note, count(q.id) AS asked,
               count(q.id) FILTER (WHERE q.status IN ('PAID', 'SETTLED') AND q.resolved_at <= r.resolved_at) AS paid
          FROM wallet.money_requests r
          JOIN wallet.asks a ON a.id = r.ask_id
          JOIN wallet.money_requests q ON q.ask_id = r.ask_id AND q.status NOT IN ('CANCELED', 'DECLINED')
         WHERE r.transfer_id = ? GROUP BY a.id, a.note, a.merchant_name, r.resolved_at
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
        reward = legs.sum { it[:reward_amount] }
        to_payer(legs, "receipt", "receipt/#{order[:id]}",
                 merchant: order[:merchant], merchant_reference: order[:merchant_reference], order_id: order[:id],
                 amount_minor: order[:amount] - reward, reward_minor: reward, currency: order[:currency],
                 paid_at: order[:completed_at].utc.iso8601, **tax_on(order),
                 payments: legs.map { { method: it[:method], amount_minor: it[:amount], brand: it[:brand], last4: it[:last4] } })
      end

      def refund(payload, at)
        order = order(payload.fetch("order_id"))
        leg = payment_legs(order[:id]).find { it[:id] == payload["payment_id"] }
        return unless leg

        to_payer([leg], "refund", "refund/#{payload.fetch('refund_id')}",
                 merchant: order[:merchant], order_id: order[:id], method: leg[:method], brand: leg[:brand],
                 last4: leg[:last4], refunded_at: at, currency: payload.fetch("currency"),
                 amount_minor: payload.fetch("amount_minor") - payload["reward_minor"].to_i,
                 reward_minor: payload["reward_minor"].to_i)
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

      # Raising a goal starts a new one, so the amount is part of what is sent once.
      def pot_goal(payload, _at)
        pot = @db[Sequel[:wallet][:pots]].where(id: payload.fetch("pot_id"), status: "OPEN").first or return
        goal = payload.fetch("goal_minor")
        to_buyer(wallet_owner(pot[:wallet_id]), "pot_goal_reached", "pot_goal/#{pot[:id]}/#{goal}",
                 pot_id: pot[:id], pot: pot[:name], amount_minor: goal, currency: payload.fetch("currency"),
                 since: pot[:created_at].utc.iso8601)
      end

      def transfer(payload, at)
        from, to = %w[from_wallet_id to_wallet_id].map { wallet_owner(payload.fetch(it)) }
        from_email, to_email = [from, to].map { Contacts.buyer_email(@db, it) || "A sandbox guest" }
        id = payload.fetch("transfer_id")
        request = @db.fetch(PAID_REQUEST, id).first.to_h
        note = { note: request[:note] }.compact
        [to_buyer(from, "money_sent", "money_sent/#{id}", at:, counterparty: to_email, **note, **amount(payload)),
         to_buyer(to, "money_received", "money_received/#{id}", at:, counterparty: from_email, **request, **amount(payload))]
      end

      def money_requested(payload, _at)
        ask_payer(payload, "money_requested", "money_requested/#{payload.fetch('request_id')}")
      end

      def request_reminder(payload, _at)
        ask_payer(payload, "request_reminder", "request_reminder/#{payload.fetch('request_id')}/#{payload.fetch('reminder')}")
      end

      def request_declined(payload, _at)
        request = @db.fetch("#{REQUEST} WHERE r.id = ?", payload.fetch("request_id")).first or return
        to_buyer(request[:requester_id], "request_declined", "request_declined/#{request[:id]}",
                 counterparty: request[:payer_email], **request.slice(:amount_minor, :currency, :note, :merchant))
      end

      # The person asked may not have an account. Nothing is sent once the
      # request was answered or taken back, or to someone who blocked the asker.
      def ask_payer(payload, template, dedupe_key)
        request = @db.fetch("#{REQUEST} WHERE r.id = ?", payload.fetch("request_id")).first or return
        return if request[:status] != "OPEN" || request[:blocked]

        owner = request[:payer_id] && "buyer:#{request[:payer_id]}"
        data = { request_id: request[:id], new_here: owner.nil?, expires_at: request[:expires_at].utc.iso8601,
                 **request.slice(:requester, :amount_minor, :currency, :note, :merchant) }
        Queue.enqueue(@db, template:, to: request[:payer_email], dedupe_key:, owner:, expires_at: request[:expires_at], data:)
      end

      def payout_paid(payload, at)
        to_merchant(payload, "payout_paid", payload.fetch("payout_id"), payout_id: payload["payout_id"], at:)
      end

      def payout_failed(payload, _at)
        to_merchant(payload, "payout_failed", payload.fetch("payout_id"), payout_id: payload["payout_id"])
      end

      # An instant payout that goes the standard way after all.
      def payout_slower(payload, _at)
        to_merchant(payload, "payout_slower", payload.fetch("payout_id"), payout_id: payload["payout_id"],
                                                                          waived_fee_minor: payload["waived_fee_minor"])
      end

      def payout_account_changed(payload, _at)
        write_to_merchant(payload, "payout_account_changed", "#{payload.fetch('merchant_id')}/#{payload.fetch('changed_at')}",
                          **payload.slice("bank_name", "last4", "changed_at").transform_keys(&:to_sym))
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

      def to_merchant(payload, template, record_id, **)
        write_to_merchant(payload, template, record_id, **amount(payload), **)
      end

      # One email per contact, each with its own key.
      def write_to_merchant(payload, template, record_id, **data)
        merchant_id = payload.fetch("merchant_id")
        merchant = @db[Sequel[:onboarding][:merchants]].where(id: merchant_id).get(:name)
        Contacts.merchant_emails(@db, merchant_id).map do |email|
          Queue.enqueue(@db, template:, to: email, dedupe_key: "#{template}/#{record_id}/#{email}",
                             owner: "merchant:#{merchant_id}", data: { merchant:, **data })
        end
      end

      def amount(payload) = { amount_minor: payload.fetch("amount_minor"), currency: payload.fetch("currency") }

      def wallet_owner(wallet_id) = @db[Sequel[:wallet][:wallets]].where(id: wallet_id).get(:owner_id)

      def order(id)
        @db[Sequel[:orders][:orders].as(:o)].join(Sequel[:onboarding][:merchants].as(:m), { id: Sequel[:o][:merchant_id] })
                                            .where(Sequel[:o][:id] => id)
                                            .select(Sequel[:o][:id], :amount, :currency, :merchant_reference, :completed_at,
                                                    Sequel[:m][:name].as(:merchant), Sequel[:m][:tax_number]).first!
      end

      # The tax inside an order, by rate, with the number the shop prints beside it.
      def tax_on(order)
        taxes = @db[Sequel[:orders][:order_lines]].where(order_id: order[:id]).exclude(tax: 0).group(:tax_name, :tax_ppm)
                                                  .order(:tax_name, :tax_ppm)
                                                  .select(:tax_name, :tax_ppm, Sequel.function(:sum, :tax).as(:amount)).all
        return {} if taxes.empty?

        { tax_number: order[:tax_number],
          taxes: taxes.map { { name: it[:tax_name], percent_ppm: it[:tax_ppm], amount_minor: it[:amount].to_i } } }
      end

      def payment_legs(order_id) = @db.fetch(PAYMENT_LEGS, order_id).all
    end
  end
end
