# frozen_string_literal: true

require "json"

module Placement
  # One shop's copy on one cluster: writes rows into it. The rows come as the
  # database's own JSON, from a snapshot or a changefeed.
  #
  # A copied journal keeps its id and the shop's postings. Postings to
  # anybody else's account (a wallet, our fees) point at this cluster's
  # other_cluster account instead, so every journal still adds up to zero, the
  # shop's balances come out the same, and nobody else's accounts are here.
  # What other_cluster holds is then exactly what the two clusters owe
  # each other (Audit).
  class Copy
    COPIES = Sequel[:placement][:copies]
    SHARDS = 16

    attr_reader :db, :merchant_id

    # from: the cluster it is copied from, nil where nothing is written.
    def initialize(db, from, merchant_id)
      @db = db
      @from = from
      @merchant_id = merchant_id
    end

    def through(part) = @db[COPIES].where(merchant_id:, part:).get(Sequel.cast(:through, :string))

    def begin!(part, through)
      @db[COPIES].insert_conflict(target: %i[merchant_id part], update: { through: }).insert(merchant_id:, part:, through:)
    end

    # The shop lives here now, so nothing is copied to it.
    def end! = @db[COPIES].where(merchant_id:, part: "sales").delete

    # Runs the block, which copies the shop as it was at a moment page by page.
    # Each page asks whether the import still counts: another mover may have
    # started its own, and perhaps finished it.
    def import(moment)
      begin!("import", moment)
      yield
      transaction do
        still_importing!(moment)
        @db[COPIES].where(merchant_id:, part: "import").delete
        Catalog::PARTS.each { begin!(it, moment) }
      end
    end

    # Must run inside a transaction.
    def still_importing!(moment)
      return if @db[COPIES].where(merchant_id:, part: "import", through: Sequel.lit("?::DECIMAL", moment)).for_share.any?

      raise Overtaken, "another mover is copying this shop"
    end

    # Writes all changes up to a moment in one transaction, so a copy is
    # always the shop as it once was, never something in between.
    # changes: {table name => {written: [row], deleted: [key]}}
    def apply(part, from:, through:, changes:)
      transaction do
        moved = @db[COPIES].where(merchant_id:, part:, through: Sequel.lit("?::DECIMAL", from))
                           .update(through: Sequel.lit("?::DECIMAL", through), updated_at: Sequel::CURRENT_TIMESTAMP)
        raise Overtaken, "another mover is copying this shop" if moved.zero?

        Catalog.part(part).each do |table|
          rows, gone = changes[table.name]&.values_at(:written, :deleted)
          write(table, rows) if rows&.any?
          delete(table, gone) if gone&.any?
        end
      end
    end

    # Adds or replaces rows. Must run inside a transaction.
    def write(table, rows)
      Visitors.open!(@db, @from, rows.filter_map { it["wallet_id"] }.uniq) if table.name == "payments.payments"
      return write_postings(table, rows) if table.name == "ledger.postings"

      insert(table, rows)
    end

    def transaction(&) = Jwallet::Shared::Db.transaction(@db, &)

    # The shop's own ledger accounts.
    def accounts = @db[Ledger::ACCOUNTS].where(owner_type: "merchant", owner_id: merchant_id).select_map(:id).to_set

    private

    def insert(table, rows, returning: nil)
      columns = Catalog.columns(@db, table)
      list = columns.map { %("#{it}") }.join(", ")
      target = table.key.join(", ")
      settled = columns - table.key
      conflict = if table.ledger || settled.empty? then "NOTHING"
                 else "UPDATE SET #{settled.map { %("#{it}" = excluded."#{it}") }.join(', ')}"
                 end
      extra = table.name == "onboarding.merchants" ? [", lives_here", ", false"] : ["", ""]
      sql = "INSERT INTO #{table} (#{list}#{extra[0]}) " \
            "SELECT #{list}#{extra[1]} FROM json_populate_recordset(NULL::#{table}, ?::JSONB) " \
            "ON CONFLICT (#{target}) DO #{conflict}"
      return @db[sql, JSON.generate(rows)].insert unless returning

      @db["#{sql} RETURNING #{returning}", JSON.generate(rows)].all
    end

    def write_postings(table, rows)
      mine = accounts
      other = Ledger.platform_account(@db, OTHER, rows.first["currency"])
      rows = rows.map { mine.include?(it["ledger_account_id"]) ? it : it.merge("ledger_account_id" => other) }
      new = insert(table, rows, returning: "ledger_account_id, amount")
      add_to_other(other, new.select { it[:ledger_account_id] == other }.sum { it[:amount] })
    end

    # The shop's balances are copied as rows of their own. Only what stands
    # for everybody else is added up here, from postings that are really new.
    def add_to_other(other, amount)
      return if amount.zero?

      @db[Ledger::BALANCE_SHARDS]
        .insert_conflict(target: %i[ledger_account_id shard],
                         update: { amount: Sequel[:balance_shards][:amount] + amount, updated_at: Sequel::CURRENT_TIMESTAMP })
        .insert(ledger_account_id: other, shard: rand(SHARDS), amount:)
    end

    def delete(table, keys)
      return if table.ledger

      schema, name = table.name.split(".").map(&:to_sym)
      keys.each { |key| @db[Sequel[schema][name]].where(table.key.zip(key).to_h).delete }
    end
  end
end
