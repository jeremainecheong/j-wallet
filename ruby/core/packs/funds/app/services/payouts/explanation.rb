# frozen_string_literal: true

module Payouts
  # Explains a payout by its components: each claimed posting on the
  # merchant's available account and the journal behind it (a funds release
  # of payments, a hold, a release back from an earlier payout, a refund).
  #
  # Reporting may call a payout complete only when the completion marker
  # (the initiation journal) is present, the number of components matches
  # the manifest, and components minus the payout offset sum to zero. A zero
  # sum alone is not enough: an empty set also sums to zero. The offset is
  # what reached the bank, the fee, and what went back to the balance.
  class Explanation
    def initialize(db)
      @db = db
    end

    def call(payout)
      components = components_of(payout)
      marker = @db[Ledger::JOURNALS].where(id: payout[:journal_id], kind: "payout_initiated").count == 1
      total = components.sum { |c| c[:amount] }
      {
        "payout" => Payouts.to_h(payout),
        "components" => components.map { |c| component(c) },
        "components_total_minor" => total,
        "complete" => marker && components.size == payout[:component_count] && total == claimed(payout)
      }
    end

    private

    # What the claimed postings add up to: the payout, its fee, and what went
    # straight back to the balance.
    def claimed(payout) = payout.values_at(:amount, :fee, :waived_fee, :remainder).sum

    def components_of(payout)
      @db.from(ITEMS.as(:i))
         .join(Ledger::JOURNALS, { id: Sequel[:i][:journal_id] }, table_alias: :j)
         .where(Sequel[:i][:payout_id] => payout[:id])
         .order(Sequel[:j][:created_at], Sequel[:i][:posting_id])
         .select(Sequel[:i][:posting_id], Sequel[:i][:amount], Sequel[:j][:id].as(:journal_id), Sequel[:j][:kind],
                 Sequel[:j][:reference_type], Sequel[:j][:reference_id]).all
    end

    def component(row)
      {
        "posting_id" => row[:posting_id], "amount_minor" => row[:amount], "journal_id" => row[:journal_id], "kind" => row[:kind],
        "reference_type" => row[:reference_type], "reference_id" => row[:reference_id]
      }
    end
  end
end
