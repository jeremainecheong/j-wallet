# frozen_string_literal: true

module Placement
  # Which of the changed rows belong to a shop. The feed carries every shop's.
  # Rows that only name their parent are looked up: among the changes first,
  # then in the copy, which has all of the shop's parents.
  class Whose
    def initialize(copy, rows)
      @copy = copy
      @rows = Hash.new { |all, name| all[name] = [] }
      rows.each { |(table, _), row| @rows[table.name] << row if row }
      @parents = {}
    end

    def shops?(table, row)
      case table.shop
      when :journal then journals.include?(row[table.name == "ledger.journals" ? "id" : "journal_id"])
      when Hash
        column, parent = table.shop.first
        parents(table, parent, column.to_s).include?(row[column.to_s])
      else row[table.shop.to_s] == Catalog.value(table, @copy.merchant_id)
      end
    end

    private

    # A journal is the shop's when it changes one of the shop's accounts. All
    # its postings were committed with it, so they are among the same changes.
    def journals
      @journals ||= begin
        accounts = own_accounts
        @rows["ledger.postings"].filter_map { it["journal_id"] if accounts.include?(it["ledger_account_id"]) }.to_set
      end
    end

    def own_accounts
      @own_accounts ||= @copy.accounts + changed("ledger.ledger_accounts")
    end

    def parents(table, name, column)
      return own_accounts if name == "ledger.ledger_accounts"

      @parents[table.name] ||= begin
        here = changed(name)
        asked = @rows[table.name].filter_map { it[column] }.uniq - here.to_a
        schema, parent = name.split(".").map(&:to_sym)
        known = asked.each_slice(500).flat_map do |ids|
          @copy.db[Sequel[schema][parent]].where(id: ids, merchant_id: @copy.merchant_id).select_map(:id)
        end
        here | known
      end
    end

    def changed(name)
      table = Catalog[name]
      @rows[name].filter_map { it["id"] if it[table.shop.to_s] == Catalog.value(table, @copy.merchant_id) }.to_set
    end
  end
end
