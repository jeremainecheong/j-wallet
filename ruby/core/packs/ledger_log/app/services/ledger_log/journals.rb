# frozen_string_literal: true

module LedgerLog
  # Reads journals as the log writes them down.
  module Journals
    JOURNALS_SQL = <<~SQL
      SELECT j.id, j.kind, j.reference_type, j.reference_id, j.reverses_journal_id, j.created_at
        FROM unnest(string_to_array(:ids, ',')::UUID[]) AS wanted (id)
        INNER LOOKUP JOIN ledger.journals AS j ON j.id = wanted.id
       ORDER BY j.created_at, j.id
    SQL
    POSTINGS_SQL = <<~SQL
      SELECT p.id, p.journal_id, p.ledger_account_id, p.amount, p.currency, a.owner_type, a.owner_id, a.purpose
        FROM unnest(string_to_array(:ids, ',')::UUID[]) AS wanted (id)
        INNER LOOKUP JOIN ledger.postings@postings_of_journal AS p ON p.journal_id = wanted.id
        INNER LOOKUP JOIN ledger.ledger_accounts AS a ON a.id = p.ledger_account_id
    SQL

    module_function

    # [[journal, its postings], ...], oldest first.
    def read(db, ids)
      return [] if ids.empty?

      ids = ids.join(",")
      postings = db.fetch(POSTINGS_SQL, ids:).all.group_by { it[:journal_id] }
      db.fetch(JOURNALS_SQL, ids:).all.map { |journal| [journal, postings.fetch(journal[:id], [])] }
    end
  end
end
