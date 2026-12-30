# frozen_string_literal: true

module Placement
  # Compares a shop on two clusters, every row of every table, inside the
  # databases: each adds up a hash of its rows, and the sums must agree.
  # Rows are compared as they are copied, so the postings of other people's
  # accounts count as one.
  module Audit
    module_function

    # {table name => [[rows, hash] on one, [rows, hash] on the other]} for the
    # tables that differ. at and copy_at: moments on each cluster's clock.
    def differences(source, copy, merchant_id, part:, at: nil, copy_at: nil)
      Catalog.part(part).filter_map do |table|
        pair = [Thread.new { fingerprint(source, table, merchant_id, at) },
                Thread.new { fingerprint(copy, table, merchant_id, copy_at) }].map(&:value)
        [table.name, pair] if pair.uniq.size > 1
      end.to_h
    end

    # What the shop's own accounts hold, by purpose and currency.
    def balances(db, merchant_id)
      accounts = db[Ledger::ACCOUNTS].where(owner_type: "merchant", owner_id: merchant_id)
                                     .select_map(%i[id purpose currency])
      held = Ledger.balances(db, accounts.map(&:first))
      accounts.to_h { |id, purpose, currency| [[purpose, currency], held.fetch(id, 0)] }
    end

    # What the two clusters owe each other must cancel out, not counting the
    # copies. A copy that is up to date holds the same as the shop itself, so
    # one side's copies are taken off. {currency => minor units out}, {} when right.
    def owed(home, away)
      sums = [home, away].map do |db|
        db[Ledger::ACCOUNTS].where(owner_type: "platform", purpose: OTHER).select_map(%i[currency id])
                            .to_h { |currency, id| [currency, Ledger.balance(db, id)] }
      end
      copies = [home, away].flat_map { |db| copied_balances(db).to_a }
      by_currency = (sums.flat_map(&:to_a) + copies).group_by(&:first)
      by_currency.transform_values { |pairs| pairs.sum(&:last) }.reject { |_, sum| sum.zero? }
    end

    # {currency => what the shops that do not live here hold in their copies}
    def copied_balances(db)
      accounts = db[Ledger::ACCOUNTS].where(owner_type: "merchant", owner_id: Merchants.elsewhere(db)).select_hash(:id, :currency)
      Ledger.balances(db, accounts.keys).group_by { |id, _| accounts[id] }.transform_values { |held| held.sum(&:last) }
    end

    def fingerprint(db, table, merchant_id, at)
      columns = Catalog.columns(db, table).map { %("#{it}") }
      columns -= ['"ledger_account_id"'] if table.name == "ledger.postings"
      whose = if table.name == "ledger.postings"
                ", CASE WHEN #{own('ledger_account_id',
                                   merchant_id)} THEN ledger_account_id END"
              else
                ""
              end
      row = db.fetch("SELECT count(*) AS rows, COALESCE(xor_agg(fnv64a(row_to_json(r)::STRING)), 0) AS hash " \
                     "FROM (SELECT #{columns.join(', ')}#{whose} FROM #{table} WHERE #{condition(table.name,
                                                                                                 merchant_id)}) AS r " \
                     "#{"AS OF SYSTEM TIME '#{at}'" if at}").first
      row.values_at(:rows, :hash)
    end

    # The rows of a table that belong to the shop, as SQL.
    def condition(name, merchant_id)
      table = Catalog[name]
      case table.shop
      when :journal
        column = name == "ledger.journals" ? "id" : "journal_id"
        "#{column} IN (SELECT journal_id FROM ledger.postings@postings_of_account WHERE #{own('ledger_account_id', merchant_id)})"
      when Hash
        column, parent = table.shop.first
        "#{column} IN (SELECT id FROM #{parent} WHERE #{condition(parent, merchant_id)})"
      else
        mine = "#{table.shop} = '#{Catalog.value(table, merchant_id)}'"
        name == "ledger.ledger_accounts" ? "owner_type = 'merchant' AND #{mine}" : mine
      end
    end

    def own(column, merchant_id)
      "#{column} IN (SELECT id FROM ledger.ledger_accounts WHERE owner_type = 'merchant' AND owner_id = '#{merchant_id}')"
    end
  end
end
