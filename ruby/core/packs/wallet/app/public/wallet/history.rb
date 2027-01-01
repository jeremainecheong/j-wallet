# frozen_string_literal: true

require "base64"
require "time"

module Wallet
  # The wallet's statement: each posting on its available-balance ledger
  # account, newest first, with what explains it (the order and merchant for a
  # payment, release or refund; the other buyer for a transfer), plus the
  # owner's card purchases so it doubles as a purchase history.
  #
  # A read model only. It joins the tables that own each kind of reference by
  # SQL instead of calling their packs, because those packs depend on this one.
  module History
    DEFAULT_LIMIT = 20
    MAX_LIMIT = 100

    KINDS = {
      "test_funding" => :test_funds,
      "card_topup" => :card_top_up,
      "bank_topup_advance" => :bank_top_up,
      "bank_topup" => :bank_top_up,
      "bank_topup_return" => :top_up_returned,
      "topup_chargeback" => :top_up_returned,
      "owed_repayment" => :owed_repaid,
      "wallet_payment" => :order_payment,
      "wallet_hold" => :order_payment,
      "wallet_hold_release" => :payment_released,
      "wallet_refund" => :refund,
      # A shop in another cell (Placement).
      "sent_to_other_cluster" => :order_payment,
      "returned_from_other_cluster" => :payment_released,
      "arrived_from_other_cluster" => :refund,
      "card_payment" => :card_payment,
      "card_refund" => :card_refund,
      "prepaid_payment" => :prepaid_payment,
      "prepaid_refund" => :prepaid_refund,
      "pot_deposit" => :pot_deposit,
      "pot_withdrawal" => :pot_withdrawal,
      "pot_round_up" => :round_up
    }.freeze

    Entry = Data.define(:id, :kind, :amount, :created_at, :order_id, :order_reference, :merchant_name,
                        :counterparty_owner_id, :counterparty_email, :journal_id, :card_brand, :card_last4, :pending,
                        :money_request_id, :note, :bank_name, :bank_last4, :reward_minor, :pot_name, :planned)
    Page = Data.define(:entries, :next_cursor)

    # What moved, newest first, without explaining it: ledger postings on the
    # wallet's account in one statement, and in another the owner's card
    # payments of orders in the wallet's currency and the refunds of those
    # (no posting: the card paid and is paid back).
    #
    # Each source takes only its newest :limit rows before the cursor (an
    # index range scan), so a page costs the same for a wallet with ten
    # postings as for one with a hundred thousand. Explain then looks up only
    # the kinds of thing the page holds. One statement joining every table
    # that could explain a row took CockroachDB longer to plan than all of
    # these take to run.
    POSTINGS_SQL = <<~SQL
      SELECT p.id, p.amount, p.currency, p.created_at, p.journal_id, j.kind, j.reference_type, j.reference_id
        FROM ledger.postings AS p
        INNER LOOKUP JOIN ledger.journals AS j ON j.id = p.journal_id
       WHERE p.ledger_account_id = :ledger_account_id
         AND (p.created_at, p.id) < (:before_at::TIMESTAMPTZ, :before_id::UUID)
       ORDER BY p.created_at DESC, p.id DESC LIMIT :limit
    SQL

    CARDS_SQL = <<~SQL
      (SELECT a.id, -a.amount AS amount, a.currency, a.created_at, 'card_payment' AS kind, a.order_id,
              a.stripe_payment_method_id, false AS pending, a.reward_amount
         FROM payments.payment_attempts AS a
        WHERE a.buyer_id = :owner_id AND a.kind = 'ORDER' AND a.currency = :currency
          AND a.status IN ('CAPTURED', 'AUTHORIZED', 'CAPTURE_REQUESTED')
          AND (a.created_at, a.id) < (:before_at::TIMESTAMPTZ, :before_id::UUID)
        ORDER BY a.created_at DESC, a.id DESC LIMIT :limit)
      UNION ALL
      (SELECT r.id, r.amount, r.currency, r.created_at, 'card_refund', a.order_id,
              a.stripe_payment_method_id, r.status = 'PENDING', 0::INT8
         FROM payments.payment_attempts AS a
         INNER LOOKUP JOIN payments.payments AS pay ON pay.payment_attempt_id = a.id
                AND pay.payment_attempt_id IS NOT NULL AND pay.method = 'CARD'
         INNER LOOKUP JOIN payments.refunds AS r ON r.payment_id = pay.id AND r.status IN ('PENDING', 'SUCCEEDED')
        WHERE a.buyer_id = :owner_id AND a.kind = 'ORDER' AND a.currency = :currency
          AND (r.created_at, r.id) < (:before_at::TIMESTAMPTZ, :before_id::UUID)
        ORDER BY r.created_at DESC, r.id DESC LIMIT :limit)
    SQL

    # Purchases a reward paid for in full: nothing left the wallet, but the
    # buyer still bought something.
    REWARDS_SQL = <<~SQL
      SELECT id, 0::INT8 AS amount, currency, created_at, journal_id, 'wallet_payment' AS kind,
             'payments.payment' AS reference_type, id AS reference_id
        FROM payments.payments@payments_all_reward
       WHERE wallet_id = :wallet_id AND reward_amount = amount
         AND (created_at, id) < (:before_at::TIMESTAMPTZ, :before_id::UUID)
       ORDER BY created_at DESC, id DESC LIMIT :limit
    SQL

    # Bought with a gift card or a deal, and what came back to it. The wallet's
    # balance never moved.
    PREPAID_SQL = <<~SQL
      (SELECT id, -amount AS amount, currency, created_at, 'prepaid_payment' AS kind, order_id
         FROM payments.payments@payments_prepaid_by_buyer
        WHERE buyer_id = :owner_id AND method = 'PREPAID' AND currency = :currency
          AND (created_at, id) < (:before_at::TIMESTAMPTZ, :before_id::UUID)
        ORDER BY created_at DESC, id DESC LIMIT :limit)
      UNION ALL
      (SELECT r.id, r.amount, r.currency, r.created_at, 'prepaid_refund', p.order_id
         FROM payments.payments@payments_prepaid_by_buyer AS p
         INNER LOOKUP JOIN payments.refunds AS r ON r.payment_id = p.id
        WHERE p.buyer_id = :owner_id AND p.method = 'PREPAID' AND p.currency = :currency
          AND (r.created_at, r.id) < (:before_at::TIMESTAMPTZ, :before_id::UUID)
        ORDER BY r.created_at DESC, r.id DESC LIMIT :limit)
    SQL

    # Sorts after every real posting, so the first page starts at the newest.
    NEWEST = ["9999-12-31T00:00:00Z", "ffffffff-ffff-ffff-ffff-ffffffffffff"].freeze

    module_function

    # Returns a Page of up to limit entries older than cursor (nil for the
    # newest). filter: what Search takes, to find some of them.
    def list(db, wallet_id:, limit: DEFAULT_LIMIT, cursor: nil, **filter)
      wallet = Wallet.find!(db, wallet_id)
      limit = limit.to_i.zero? ? DEFAULT_LIMIT : limit.to_i
      raise InvalidRequest, "limit must be between 1 and #{MAX_LIMIT}" unless limit.between?(1, MAX_LIMIT)
      return Search.new(db, wallet, **filter).page(limit:, cursor:) if filter.any?

      before_at, before_id = cursor.to_s.empty? ? NEWEST : decode(cursor)
      rows = movements(db, wallet, before_at:, before_id:, limit: limit + 1)
      more = rows.size > limit
      entries = Explain.new(db, wallet).call(rows.first(limit)).map { |row| entry(row) }
      Page.new(entries:, next_cursor: more ? encode(*position(rows[limit - 1])) : nil)
    end

    def movements(db, wallet, **page)
      postings = db.fetch(POSTINGS_SQL, ledger_account_id: wallet[:ledger_account_id], **page).all
      cards = paid_by_card?(db, wallet) ? card_movements(db, wallet, **page) : []
      free = db.fetch(REWARDS_SQL, wallet_id: wallet[:id], **page).all
      ahead = pays_ahead?(db, wallet) ? db.fetch(PREPAID_SQL, **wallet.slice(:owner_id, :currency), **page).all : []
      (postings + cards + free + ahead).sort_by { |row| [row[:created_at], row[:id]] }.reverse.first(page.fetch(:limit))
    end

    # Most wallets have never paid by card. This check costs a sixth of what
    # CockroachDB needs to plan CARDS_SQL and find nothing.
    def paid_by_card?(db, wallet)
      !db[Sequel[:payments][:payment_attempts]].where(buyer_id: wallet[:owner_id]).limit(1).get(1).nil?
    end

    def pays_ahead?(db, wallet)
      !db[Sequel[:prepaid][:credits]].where(owner_id: wallet[:owner_id]).limit(1).get(1).nil?
    end

    def card_movements(db, wallet, **page)
      db.fetch(CARDS_SQL, owner_id: wallet[:owner_id], currency: wallet[:currency], **page).all
    end

    def entry(row)
      Entry.new(id: row[:id], kind: kind(row), journal_id: row[:journal_id], created_at: row[:created_at],
                amount: Jwallet::Shared::Money.new(amount_minor: row[:amount], currency: row[:currency]),
                order_id: row[:order_id], order_reference: row[:merchant_reference], merchant_name: row[:merchant_name],
                counterparty_owner_id: row[:counterparty_owner_id], counterparty_email: row[:counterparty_email],
                card_brand: row[:card_brand], card_last4: row[:card_last4], pending: row[:pending] == true,
                money_request_id: row[:money_request_id], note: row[:note],
                bank_name: row[:bank_name], bank_last4: row[:bank_last4], reward_minor: row[:reward_amount].to_i,
                pot_name: row[:pot_name], planned: row[:planned] || false)
    end

    def kind(row)
      return row[:amount].negative? ? :transfer_sent : :transfer_received if row[:kind] == "p2p_transfer"

      KINDS.fetch(row[:kind], :other)
    end

    # Where a row stands: what movements takes as before_at and before_id.
    def position(row) = [row[:created_at].utc.iso8601(6), row[:id]]

    def encode(before_at, before_id) = Base64.urlsafe_encode64("#{before_at}|#{before_id}", padding: false)

    def decode(cursor)
      at, id = Base64.urlsafe_decode64(cursor).split("|", 2)
      raise ArgumentError unless id && Jwallet::Shared::Ids.uuid?(id)

      [Time.iso8601(at).utc.iso8601(6), id]
    rescue ArgumentError
      raise InvalidRequest, "cursor is not valid"
    end
  end
end
