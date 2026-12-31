# frozen_string_literal: true

module Reports
  module Analytics
    # What the database remembers about ClickHouse: which start is in use, and
    # how far it has got.
    module Epoch
      EPOCHS = Sequel[:reports][:epochs]
      POSITIONS = Sequel[:reports][:positions]
      LOADS = Sequel[:reports][:loads]
      NOW = Sequel.lit("cluster_logical_timestamp()::STRING")

      module_function

      def newest(db) = db[EPOCHS].order(Sequel.desc(:epoch)).first

      # The database's own clock: a decimal, as text, with every digit.
      def now(db) = db.get(NOW)

      # ends: {partition => the offset of the next message}. Everything that was sent before is
      # loaded from the ledger, shop by shop. Yields the number, to make its tables, before anybody hears of it.
      def start(db, ends, reason:)
        epoch = now(db).to_i
        yield epoch
        Jwallet::Shared::Db.transaction(db) do
          db[EPOCHS].delete
          db[EPOCHS].insert(epoch:, version: VERSION, reason:)
          db[POSITIONS].import(%i[epoch part next_offset], ends.map { |part, offset| [epoch, part, offset] })
        end
        epoch
      end

      # {partition => next_offset}
      def positions(db, epoch) = db[POSITIONS].where(epoch:).select_hash(:part, :next_offset)

      # The moment everything has been read up to, or nil before the first word of it.
      def resolved(db, epoch)
        db[POSITIONS].where(epoch:).get(Sequel.lit("min(resolved)::STRING")).then { it unless it.nil? || it.to_i.zero? }
      end

      # reached: {partition => [next_offset, resolved or nil]}. Never goes back, so two feeds that read the
      # same topic do no harm. False when another start has taken over.
      def reach(db, epoch, reached)
        rows = reached.map do |part, (offset, resolved)|
          "(#{Integer(part)}, #{Integer(offset)}, #{db.literal(resolved || '0')}::DECIMAL)"
        end
        done = db.fetch(<<~SQL, epoch:).all
          UPDATE reports.positions AS p
             SET next_offset = GREATEST(p.next_offset, v.next_offset), resolved = GREATEST(p.resolved, v.resolved), updated_at = now()
            FROM (VALUES #{rows.join(', ')}) AS v (part, next_offset, resolved)
           WHERE p.epoch = :epoch AND p.part = v.part RETURNING p.part
        SQL
        done.size == reached.size
      end
    end
  end
end
