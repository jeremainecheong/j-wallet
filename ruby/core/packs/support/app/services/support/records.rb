# frozen_string_literal: true

module Support
  # Whose is it? Follows an order, payment, refund, dispute, payout, transfer
  # or top-up, by our number or Stripe's, to the buyer and shop behind it.
  #
  # Reads the tables that own each record by SQL, like Wallet::History,
  # because this only ever reads and needs one column from each.
  class Records
    # type, id: what the number names. amount_minor and currency may be nil.
    Record = Data.define(:type, :id, :amount_minor, :currency)

    COLUMNS = "record_id, order_id, buyer_id, merchant_id, amount, currency"
    ORDERLESS = "NULL::UUID"

    # Each finds one row by primary key.
    BY_OUR_NUMBER = {
      "order" => "SELECT id, id, #{ORDERLESS}, merchant_id, amount, currency FROM orders.orders WHERE id = :id",
      "payment" => "SELECT id, order_id, #{ORDERLESS}, #{ORDERLESS}, amount, currency FROM payments.payments WHERE id = :id",
      "refund" => "SELECT id, order_id, #{ORDERLESS}, merchant_id, amount, currency FROM payments.refunds WHERE id = :id",
      "payout" => "SELECT id, #{ORDERLESS}, #{ORDERLESS}, merchant_id, amount, currency FROM funds.payouts WHERE id = :id",
      "card_attempt" => <<~SQL,
        SELECT a.id, a.order_id, COALESCE(a.buyer_id, w.owner_id), #{ORDERLESS}, a.amount, a.currency
          FROM payments.payment_attempts AS a LEFT JOIN wallet.wallets AS w ON w.id = a.wallet_id WHERE a.id = :id
      SQL
      "dispute" => <<~SQL,
        SELECT d.id, p.order_id, #{ORDERLESS}, d.merchant_id, d.amount, d.currency
          FROM cases.disputes AS d LEFT JOIN payments.payments AS p ON p.id = d.payment_id WHERE d.id = :id
      SQL
      "transfer" => <<~SQL,
        SELECT t.id, #{ORDERLESS}, w.owner_id, #{ORDERLESS}, t.amount, t.currency
          FROM (SELECT id, amount, currency, unnest(ARRAY[from_wallet_id, to_wallet_id]) AS wallet_id
                  FROM wallet.transfers WHERE id = :id) AS t JOIN wallet.wallets AS w ON w.id = t.wallet_id
      SQL
      "topup" => <<~SQL,
        SELECT t.id, #{ORDERLESS}, w.owner_id, #{ORDERLESS}, t.amount, t.currency
          FROM wallet.topups AS t JOIN wallet.wallets AS w ON w.id = t.wallet_id WHERE t.id = :id
      SQL
      "wallet" => "SELECT id, #{ORDERLESS}, owner_id, #{ORDERLESS}, NULL::INT8, NULL::STRING FROM wallet.wallets WHERE id = :id"
    }.freeze

    # Stripe's prefix, the kind of record it is here, and where its number is kept.
    BY_STRIPE_NUMBER = {
      "pi_" => ["card_attempt", "payments.payment_attempts", "stripe_payment_intent_id"],
      "ch_" => ["payment", "payments.payments", "stripe_charge_id"],
      "re_" => ["refund", "payments.refunds", "stripe_refund_id"],
      "du_" => ["dispute", "cases.disputes", "stripe_dispute_id"],
      "dp_" => ["dispute", "cases.disputes", "stripe_dispute_id"],
      "po_" => ["payout", "funds.payouts", "stripe_payout_id"],
      "tr_" => ["payout", "funds.payouts", "stripe_transfer_id"]
    }.freeze
    CUSTOMERS_AT_STRIPE = {
      "cus_" => ["buyer", "identity.buyer_accounts", "buyer_id", "stripe_customer_id"],
      "acct_" => ["merchant", "onboarding.connected_accounts", "merchant_id", "stripe_account_id"]
    }.freeze
    STRIPE_NUMBER = /\A(#{Regexp.union(BY_STRIPE_NUMBER.keys + CUSTOMERS_AT_STRIPE.keys)})\w+\z/

    # Everyone who paid or tried to pay an order, whoever got furthest first.
    BUYERS_SQL = <<~SQL
      SELECT p.order_id, w.owner_id AS buyer_id, 1 AS rank
        FROM payments.payments AS p JOIN wallet.wallets AS w ON w.id = p.wallet_id WHERE p.order_id IN :order_ids
      UNION SELECT order_id, buyer_id, CASE status WHEN 'CAPTURED' THEN 1 WHEN 'AUTHORIZED' THEN 2 ELSE 3 END
        FROM payments.payment_attempts WHERE order_id IN :order_ids AND buyer_id IS NOT NULL
       ORDER BY rank
    SQL

    def self.number?(text) = Jwallet::Shared::Ids.uuid?(text) || STRIPE_NUMBER.match?(text)

    def initialize(db)
      @db = db
    end

    # [Search::Found], the buyer before the shop.
    def by_number(text)
      Jwallet::Shared::Ids.uuid?(text) ? by_our_number(text.downcase) : by_stripe_number(text)
    end

    def of_orders(order_ids, matched_on: "number")
      return [] if order_ids.empty?

      rows = @db[Sequel[:orders][:orders]].where(id: order_ids).select(:id, :merchant_id, :amount, :currency).to_hash(:id)
      found(rows.values_at(*order_ids).compact.map { { type: "order", record_id: it[:id], order_id: it[:id], **it } }, matched_on)
    end

    private

    def by_our_number(id)
      parts = BY_OUR_NUMBER.map { |type, sql| "SELECT '#{type}' AS type, * FROM (#{sql}) AS #{type}_row (#{COLUMNS})" }
      # The number may also be the customer's own; Directory drops the ones that are not.
      own = KINDS.map { |kind| Search::Found.new(ref: Ref.new(kind:, id:), matched_on: "number", record: nil) }
      found(@db.fetch(parts.join("\nUNION ALL\n"), id:).all, "number") + own
    end

    def by_stripe_number(text)
      prefix = text[STRIPE_NUMBER, 1]
      if (kind, table, id_column, column = CUSTOMERS_AT_STRIPE[prefix])
        id = @db.fetch("SELECT #{id_column} AS id FROM #{table} WHERE #{column} = :text", text:).get(:id)
        return id ? [Search::Found.new(ref: Ref.new(kind:, id:), matched_on: "number", record: nil)] : []
      end

      type, table, column = BY_STRIPE_NUMBER.fetch(prefix)
      id = @db.fetch("SELECT id FROM #{table} WHERE #{column} = :text LIMIT 1", text:).get(:id) or return []
      found(@db.fetch("SELECT '#{type}' AS type, * FROM (#{BY_OUR_NUMBER.fetch(type)}) AS r (#{COLUMNS})", id:).all, "number")
    end

    def found(rows, matched_on)
      order_ids = rows.filter_map { it[:order_id] }.uniq
      buyers, shops = order_ids.empty? ? [{}, {}] : behind(order_ids)
      rows.flat_map do |row|
        record = Record.new(type: row[:type], id: row[:record_id], amount_minor: row[:amount], currency: row[:currency])
        people = [row[:buyer_id], *buyers[row[:order_id]]].compact.uniq
        shop = row[:merchant_id] || shops[row[:order_id]]
        refs = people.map { Ref.new(kind: "buyer", id: it) } + [shop && Ref.new(kind: "merchant", id: shop)].compact
        refs.map { |ref| Search::Found.new(ref:, matched_on:, record:) }
      end
    end

    # [{order_id => buyer ids}, {order_id => shop id}]
    def behind(order_ids)
      [@db.fetch(BUYERS_SQL, order_ids:).to_hash_groups(:order_id, :buyer_id),
       @db[Sequel[:orders][:orders]].where(id: order_ids).select_hash(:id, :merchant_id)]
    end
  end
end
