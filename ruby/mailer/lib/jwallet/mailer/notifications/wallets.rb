# frozen_string_literal: true

module Jwallet
  module Mailer
    class Notifications
      # Money added to a wallet, and money between people.
      module Wallets
        HANDLERS = {
          "wallet.topped_up" => :top_up,
          "wallet.topup_returned" => :top_up_returned,
          "wallet.transfer.completed" => :transfer,
          "wallet.request.created" => :money_requested,
          "wallet.request.reminded" => :request_reminder,
          "wallet.request.declined" => :request_declined
        }.freeze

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

        SCHEDULE_RUNS = Sequel[:wallet][:schedule_runs]

        private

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
          request = @db.fetch(PAID_REQUEST, id).first.to_h
          # Or what the sender wrote when they planned it.
          note = { note: request[:note] || @db[SCHEDULE_RUNS].where(transfer_id: id).get(:note) }.compact
          [to_buyer(from, "money_sent", "money_sent/#{id}", at:, counterparty: to_email, **note, **amount(payload)),
           to_buyer(to, "money_received", "money_received/#{id}", at:, counterparty: from_email, **request, **note,
                                                                  **amount(payload))]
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
      end
    end
  end
end
