# frozen_string_literal: true

require "base64"
require "time"

module Wallet
  # The wallet's statement: each posting on its available-balance ledger
  # account, newest first, with what explains it (the order and merchant for a
  # payment, release or refund; the other buyer for a transfer).
  #
  # A read model only. It joins the tables that own each kind of reference by
  # SQL instead of calling their packs, because those packs depend on this one.
  module History
    DEFAULT_LIMIT = 20
    MAX_LIMIT = 100

    KINDS = {
      "test_funding" => :test_funds,
      "card_topup" => :card_top_up,
      "wallet_payment" => :order_payment,
      "wallet_hold" => :order_payment,
      "wallet_hold_release" => :payment_released,
      "wallet_refund" => :refund
    }.freeze

    Entry = Data.define(:id, :kind, :amount, :created_at, :order_id, :order_reference, :merchant_name,
                        :counterparty_owner_id, :journal_id)
    Page = Data.define(:entries, :next_cursor)

    SQL = <<~SQL
      SELECT p.id, p.amount, p.currency, p.created_at, p.journal_id, j.kind,
             o.id AS order_id, o.merchant_reference, m.name AS merchant_name,
             CASE WHEN t.from_wallet_id = w.id THEN tw.owner_id ELSE fw.owner_id END AS counterparty_owner_id
      FROM wallet.wallets AS w
      JOIN ledger.postings AS p ON p.ledger_account_id = w.ledger_account_id
      JOIN ledger.journals AS j ON j.id = p.journal_id
      LEFT JOIN payments.payments AS pay ON j.reference_type = 'payments.payment' AND pay.id = j.reference_id
      LEFT JOIN orders.funding_plans AS fp ON j.reference_type = 'orders.funding_plan' AND fp.id = j.reference_id
      LEFT JOIN payments.refunds AS ref ON j.reference_type = 'payments.refund' AND ref.id = j.reference_id
      LEFT JOIN orders.orders AS o ON o.id = COALESCE(pay.order_id, fp.order_id, ref.order_id)
      LEFT JOIN onboarding.merchants AS m ON m.id = o.merchant_id
      LEFT JOIN wallet.transfers AS t ON j.reference_type = 'wallet.transfer' AND t.id = j.reference_id
      LEFT JOIN wallet.wallets AS tw ON tw.id = t.to_wallet_id
      LEFT JOIN wallet.wallets AS fw ON fw.id = t.from_wallet_id
      WHERE w.id = :wallet_id AND (p.created_at, p.id) < (:before_at::TIMESTAMPTZ, :before_id::UUID)
      ORDER BY p.created_at DESC, p.id DESC
      LIMIT :limit
    SQL

    # Sorts after every real posting, so the first page starts at the newest.
    NEWEST = ["9999-12-31T00:00:00Z", "ffffffff-ffff-ffff-ffff-ffffffffffff"].freeze

    module_function

    # Returns a Page of up to limit entries older than cursor (nil for the newest).
    def list(db, wallet_id:, limit: DEFAULT_LIMIT, cursor: nil)
      Wallet.find!(db, wallet_id)
      limit = limit.to_i.zero? ? DEFAULT_LIMIT : limit.to_i
      raise InvalidRequest, "limit must be between 1 and #{MAX_LIMIT}" unless limit.between?(1, MAX_LIMIT)

      before_at, before_id = cursor.to_s.empty? ? NEWEST : decode(cursor)
      rows = db.fetch(SQL, wallet_id:, before_at:, before_id:, limit: limit + 1).all
      more = rows.size > limit
      entries = rows.first(limit).map { |row| entry(row) }
      Page.new(entries:, next_cursor: more ? encode(rows[limit - 1]) : nil)
    end

    def entry(row)
      Entry.new(id: row[:id], kind: kind(row), journal_id: row[:journal_id], created_at: row[:created_at],
                amount: Jwallet::Shared::Money.new(amount_minor: row[:amount], currency: row[:currency]),
                order_id: row[:order_id], order_reference: row[:merchant_reference], merchant_name: row[:merchant_name],
                counterparty_owner_id: row[:counterparty_owner_id])
    end

    def kind(row)
      return row[:amount].negative? ? :transfer_sent : :transfer_received if row[:kind] == "p2p_transfer"

      KINDS.fetch(row[:kind], :other)
    end

    def encode(row)
      Base64.urlsafe_encode64("#{row[:created_at].utc.iso8601(6)}|#{row[:id]}", padding: false)
    end

    def decode(cursor)
      at, id = Base64.urlsafe_decode64(cursor).split("|", 2)
      raise ArgumentError unless id && Jwallet::Shared::Ids.uuid?(id)

      [Time.iso8601(at).utc.iso8601(6), id]
    rescue ArgumentError
      raise InvalidRequest, "cursor is not valid"
    end
  end
end
