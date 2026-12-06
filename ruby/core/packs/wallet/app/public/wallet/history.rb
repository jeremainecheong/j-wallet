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
      "wallet_payment" => :order_payment,
      "wallet_hold" => :order_payment,
      "wallet_hold_release" => :payment_released,
      "wallet_refund" => :refund,
      "card_payment" => :card_payment,
      "card_refund" => :card_refund
    }.freeze

    Entry = Data.define(:id, :kind, :amount, :created_at, :order_id, :order_reference, :merchant_name,
                        :counterparty_owner_id, :counterparty_email, :journal_id, :card_brand, :card_last4, :pending)
    Page = Data.define(:entries, :next_cursor)

    # Ledger postings on the wallet's account, then the owner's card payments
    # of orders in the wallet's currency and the refunds of those card
    # payments (no posting: the card paid and is paid back), merged into one
    # list by time.
    #
    # Each source takes only its newest :limit rows before the cursor (an
    # index range scan) and only those are joined, so a page costs the same
    # for a wallet with ten postings as for one with a hundred thousand.
    SQL = <<~SQL
      WITH w AS (SELECT id, owner_id, currency, ledger_account_id FROM wallet.wallets WHERE id = :wallet_id),
      recent AS (
        SELECT p.id, p.amount, p.currency, p.created_at, p.journal_id
        FROM w JOIN ledger.postings AS p ON p.ledger_account_id = w.ledger_account_id
        WHERE (p.created_at, p.id) < (:before_at::TIMESTAMPTZ, :before_id::UUID)
        ORDER BY p.created_at DESC, p.id DESC LIMIT :limit
      ),
      recent_cards AS (
        SELECT a.id, a.amount, a.currency, a.created_at, a.order_id, a.stripe_payment_method_id
        FROM w JOIN payments.payment_attempts AS a
          ON a.buyer_id = w.owner_id AND a.kind = 'ORDER' AND a.currency = w.currency
         AND a.status IN ('CAPTURED', 'AUTHORIZED', 'CAPTURE_REQUESTED')
        WHERE (a.created_at, a.id) < (:before_at::TIMESTAMPTZ, :before_id::UUID)
        ORDER BY a.created_at DESC, a.id DESC LIMIT :limit
      ),
      entries AS (
        SELECT p.id, p.amount, p.currency, p.created_at, p.journal_id, j.kind,
               o.id AS order_id, o.merchant_reference, m.name AS merchant_name,
               CASE WHEN t.from_wallet_id = w.id THEN tw.owner_id ELSE fw.owner_id END AS counterparty_owner_id,
               NULL::STRING AS card_brand, NULL::STRING AS card_last4, false AS pending
        FROM w
        JOIN recent AS p ON true
        INNER LOOKUP JOIN ledger.journals AS j ON j.id = p.journal_id
        LEFT LOOKUP JOIN payments.payments AS pay ON j.reference_type = 'payments.payment' AND pay.id = j.reference_id
        LEFT LOOKUP JOIN orders.funding_plans AS fp ON j.reference_type = 'orders.funding_plan' AND fp.id = j.reference_id
        LEFT LOOKUP JOIN payments.refunds AS ref ON j.reference_type = 'payments.refund' AND ref.id = j.reference_id
        LEFT LOOKUP JOIN orders.orders AS o ON o.id = COALESCE(pay.order_id, fp.order_id, ref.order_id)
        LEFT LOOKUP JOIN onboarding.merchants AS m ON m.id = o.merchant_id
        LEFT LOOKUP JOIN wallet.transfers AS t ON j.reference_type = 'wallet.transfer' AND t.id = j.reference_id
        LEFT LOOKUP JOIN wallet.wallets AS tw ON tw.id = t.to_wallet_id
        LEFT LOOKUP JOIN wallet.wallets AS fw ON fw.id = t.from_wallet_id
        UNION ALL
        SELECT a.id, -a.amount, a.currency, a.created_at, NULL::UUID, 'card_payment',
               o.id, o.merchant_reference, m.name, NULL::UUID, spm.brand, spm.last4, false
        FROM recent_cards AS a
        INNER LOOKUP JOIN orders.orders AS o ON o.id = a.order_id
        LEFT LOOKUP JOIN onboarding.merchants AS m ON m.id = o.merchant_id
        LEFT LOOKUP JOIN identity.saved_payment_methods AS spm ON spm.stripe_payment_method_id = a.stripe_payment_method_id
        UNION ALL
        SELECT r.id, r.amount, r.currency, r.created_at, NULL::UUID, 'card_refund',
               o.id, o.merchant_reference, m.name, NULL::UUID, spm.brand, spm.last4, r.status = 'PENDING'
        FROM w
        JOIN payments.payment_attempts AS a
          ON a.buyer_id = w.owner_id AND a.kind = 'ORDER' AND a.currency = w.currency
        INNER LOOKUP JOIN payments.payments AS pay ON pay.payment_attempt_id = a.id AND pay.method = 'CARD'
        INNER LOOKUP JOIN payments.refunds AS r ON r.payment_id = pay.id AND r.status IN ('PENDING', 'SUCCEEDED')
        INNER LOOKUP JOIN orders.orders AS o ON o.id = a.order_id
        LEFT LOOKUP JOIN onboarding.merchants AS m ON m.id = o.merchant_id
        LEFT LOOKUP JOIN identity.saved_payment_methods AS spm ON spm.stripe_payment_method_id = a.stripe_payment_method_id
        WHERE (r.created_at, r.id) < (:before_at::TIMESTAMPTZ, :before_id::UUID)
      )
      SELECT e.*, ba.email AS counterparty_email
        FROM entries AS e
        LEFT LOOKUP JOIN identity.buyer_accounts AS ba ON ba.buyer_id = e.counterparty_owner_id
       ORDER BY e.created_at DESC, e.id DESC LIMIT :limit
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
      rows = page_rows(db, wallet_id:, before_at:, before_id:, limit: limit + 1)
      more = rows.size > limit
      entries = rows.first(limit).map { |row| entry(row) }
      Page.new(entries:, next_cursor: more ? encode(rows[limit - 1]) : nil)
    end

    # The values go as bind parameters, not literals, so the SQL text is the
    # same on every call and CockroachDB reuses its plan: planning this query
    # costs more than running it.
    def page_rows(db, **params)
      db.fetch(SQL, params.to_h { |name, _| [name, :"$#{name}"] }).call(:select, params)
    end

    def entry(row)
      Entry.new(id: row[:id], kind: kind(row), journal_id: row[:journal_id], created_at: row[:created_at],
                amount: Jwallet::Shared::Money.new(amount_minor: row[:amount], currency: row[:currency]),
                order_id: row[:order_id], order_reference: row[:merchant_reference], merchant_name: row[:merchant_name],
                counterparty_owner_id: row[:counterparty_owner_id], counterparty_email: row[:counterparty_email],
                card_brand: row[:card_brand], card_last4: row[:card_last4], pending: row[:pending] == true)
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
