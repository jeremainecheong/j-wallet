# frozen_string_literal: true

module Jwallet
  module Ops
    module Queries
      # Finds the journals behind a payment, payout, refund, dispute or any
      # other business object, with every posting and the account it hit.
      #
      # A lookup is one of:
      #   "<uuid>"                 a journal id, or the reference id of any journal
      #   "<reference_type>:<uuid>" only journals with that reference type
      # Journals that reverse a found journal are included, so a lookup shows
      # corrections next to what they correct.
      class LedgerLookup
        MAX_JOURNALS = 200
        Result = Data.define(:query, :reference_type, :reference_id, :journals)

        def initialize(db)
          @db = db
        end

        def call(query)
          reference_type, reference_id = parse(query.to_s.strip)
          return Result.new(query:, reference_type:, reference_id:, journals: []) unless reference_id

          journals = find_journals(reference_type, reference_id)
          Result.new(query:, reference_type:, reference_id:, journals: with_postings(journals))
        end

        private

        def parse(query)
          type, id = query.include?(":") ? query.split(":", 2) : [nil, query]
          return [nil, nil] unless Uuid.valid?(id)
          return [nil, nil] if type && !type.match?(/\A[a-z_.]+\z/)

          [type, id.downcase]
        end

        def find_journals(reference_type, reference_id)
          ds = journals.where(reference_id:)
          ds = reference_type ? ds.where(reference_type:) : ds.or(id: reference_id)
          found = ds.order(:created_at, :id).limit(MAX_JOURNALS).all
          return found if found.empty?

          ids = found.map { |j| j[:id] }
          reversals = journals.where(reverses_journal_id: ids).exclude(id: ids).limit(MAX_JOURNALS).all
          (found + reversals).sort_by { |j| [j[:created_at], j[:id]] }.first(MAX_JOURNALS)
        end

        def with_postings(found)
          return [] if found.empty?

          postings = postings_for(found.map { |j| j[:id] }).group_by { |p| p[:journal_id] }
          found.map do |journal|
            lines = postings.fetch(journal[:id], [])
            journal.merge(postings: lines, balanced: balanced?(lines))
          end
        end

        def postings_for(journal_ids)
          p = Sequel[:p]
          a = Sequel[:a]
          @db[Sequel[:ledger][:postings].as(:p)]
            .join(Sequel[:ledger][:ledger_accounts].as(:a), id: :ledger_account_id)
            .left_join(Sequel[:onboarding][:shop_names].as(:shops), id: a[:owner_id])
            .where(p[:journal_id] => journal_ids)
            .select(*%i[id journal_id amount currency].map { p[it] }, *%i[owner_type owner_id purpose].map { a[it] },
                    a[:id].as(:account_id), Sequel[:shops][:name].as(:owner_name))
            .order(p[:journal_id], p[:amount], p[:id]).all
        end

        # Double-entry: the postings of a journal sum to zero per currency.
        def balanced?(lines)
          lines.any? && lines.group_by { |p| p[:currency] }.values.all? { |ps| ps.sum { |p| p[:amount] }.zero? }
        end

        def journals = @db[Sequel[:ledger][:journals]]
      end
    end
  end
end
