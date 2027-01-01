# frozen_string_literal: true

# What must hold for the books of one database, however they got there.
module Books
  UNEVEN = "SELECT count(*) AS n FROM (SELECT 1 FROM ledger.postings GROUP BY journal_id HAVING sum(amount) <> 0)"
  OFF = <<~SQL
    SELECT count(*) AS n FROM (
      SELECT ledger_account_id, sum(amount) AS amount FROM (
        SELECT ledger_account_id, amount FROM ledger.balances UNION ALL
        SELECT ledger_account_id, amount FROM ledger.balance_shards UNION ALL
        SELECT ledger_account_id, -amount FROM ledger.postings)
      GROUP BY ledger_account_id HAVING sum(amount) <> 0)
  SQL

  # What is wrong, in words. [] is good.
  def self.wrong(name, db)
    { UNEVEN => "journals do not add up to zero", OFF => "balances are not the sum of their postings" }
      .filter_map { |sql, what| db[sql].get(:n).then { "#{name}: #{it} #{what}" if it.positive? } }
  end
end
