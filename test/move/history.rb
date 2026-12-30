# frozen_string_literal: true

# Gives a shop years of sales in seconds. One sale is made the ordinary way,
# and its rows are then written again and again under other ids, inside the
# database. The balances follow, so the books add up as before.
class History
  TABLES = { "ledger.journals" => :id, "orders.orders" => :id, "ledger.postings" => :journal_id, "payments.payments" => :id }.freeze
  PAGE = 2_000

  def initialize(db, merchant_id, wallet_id)
    @db = db
    @merchant_id = merchant_id
    @wallet_id = wallet_id
  end

  # Returns how many sales the shop has now and what it holds.
  def write(count)
    sale = first_sale
    keys = { "orders.orders" => sale[:order], "payments.payments" => sale[:payment], "ledger.journals" => sale[:journal],
             "ledger.postings" => sale[:journal] }
    rows = TABLES.to_h do |table, column|
      [table, @db["SELECT row_to_json(t)::STRING AS row FROM #{table} AS t WHERE #{column} = ?", keys[table]].select_map(:row)]
    end
    (1...count).each_slice(PAGE) { |slice| page(rows, slice, sale) }
    balances(rows["ledger.postings"].map { JSON.parse(it) }, count - 1)
    { sales: count, pending: Funds.merchant_pending_balance(@db, @merchant_id, "USD") }
  end

  private

  def first_sale
    order = Orders.create(@db, actor: "drill", key: SecureRandom.uuid, merchant_id: @merchant_id, intent: "CAPTURE",
                               amount: Jwallet::Shared::Money.new(amount_minor: 900, currency: "USD")).fetch("id")
    payment = Payments.pay_with_wallet(@db, actor: "drill", key: SecureRandom.uuid, order_id: order, wallet_id: @wallet_id)
    { order:, payment: payment["payment_id"], journal: payment["journal_id"] }
  end

  def page(rows, slice, sale)
    postings = rows["ledger.postings"].map { JSON.parse(it)["id"] }
    @db.transaction do
      TABLES.each_key do |table|
        rows[table].each do |row|
          text = [*sale.values, *postings].reduce("?") { |sql, id| "replace(#{sql}, '#{id}', md5('#{id}' || n::STRING)::UUID::STRING)" }
          @db["INSERT INTO #{table} SELECT r.* FROM generate_series(?::INT8, ?::INT8) AS n, " \
              "LATERAL json_populate_record(NULL::#{table}, #{text}::JSONB) AS r", slice.first, slice.last, row].insert
        end
      end
    end
  end

  def balances(postings, times)
    postings.each do |posting|
      account, amount = posting.values_at("ledger_account_id", "amount")
      row = { ledger_account_id: account }
      kept = @db[Ledger::BALANCES].where(row).update(amount: Sequel[:amount] + (amount * times)) if @db[Ledger::ACCOUNTS].where(id: account).get(:non_negative)
      next if kept&.positive?

      @db[Ledger::BALANCE_SHARDS].insert_conflict(target: %i[ledger_account_id shard], update: { amount: Sequel[:balance_shards][:amount] + (amount * times) })
                                 .insert(**row, shard: 0, amount: amount * times)
    end
  end
end
