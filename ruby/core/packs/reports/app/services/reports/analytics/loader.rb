# frozen_string_literal: true

module Reports
  module Analytics
    # Brings the past of each shop into ClickHouse, while the feed brings what happens now.
    #
    # A shop is read as it was at one moment, after the feed began. So whatever
    # was committed by then comes from here, whatever came later from the feed,
    # and what comes from both is the same row.
    class Loader
      # Shops whose reports were read last come first, and only a few are taken at a time, so that
      # somebody who asks now does not wait for all the others.
      WAITING = <<~SQL
        SELECT m.id FROM onboarding.merchants AS m LEFT JOIN reports.shops AS s ON s.merchant_id = m.id
         WHERE NOT EXISTS (SELECT 1 FROM reports.loads AS l WHERE l.epoch = :epoch AND l.merchant_id = m.id AND l.through > 0)
         ORDER BY s.read_at DESC NULLS LAST, m.id LIMIT 50
      SQL
      CHANGES = 20_000
      # Not for a shop that is being emptied, or was after we had read it (Audit): what the feed wrote since would be missing.
      LOADED = <<~SQL
        INSERT INTO reports.loads AS l (epoch, merchant_id, through) VALUES (:epoch, :merchant_id, :through::DECIMAL)
        ON CONFLICT (epoch, merchant_id) DO UPDATE SET through = excluded.through, checked_at = NULL
        WHERE l.through < 0 AND -l.through < excluded.through
      SQL

      def initialize(db, client:, log:, stop: -> { false })
        @db = db
        @client = client
        @log = log
        @stop = stop
      end

      # Loads up to 50 shops, on this many threads. Returns how many it did.
      def call(threads: 1, skip: [])
        epoch = current or return 0
        store = Store.new(@client, epoch)
        waiting = @db.fetch(WAITING, epoch:).select_map(:id) - skip
        queue = waiting.each_with_object(Queue.new) { |id, all| all << id }.close
        workers = Array.new([threads, waiting.size].min) do
          Thread.new do
            Thread.current.report_on_exception = false
            count(queue) { load(store, it) }
          end
        end
        workers.sum(&:value)
      end

      # All of a shop up to now. Its reports come from ClickHouse once the feed has passed this moment.
      def load(store, merchant_id)
        as_of = Epoch.now(@db)
        stretches(merchant_id) do |starts, ends|
          return if @stop.call

          store.write(Rows.of_stretch(@db, merchant_id, starts:, ends:, as_of:))
        end
        @db[LOADED, { epoch: store.epoch, merchant_id:, through: as_of }].insert
        true
      end

      private

      def current = Epoch.newest(@db)&.then { it[:epoch] if it[:version] == VERSION }

      def count(queue)
        done = 0
        while (id = queue.pop) && !@stop.call
          done += 1 if yield(id)
        end
        done
      end

      # Times that cut the shop's history into parts of about CHANGES changes.
      def stretches(merchant_id)
        starts = first(merchant_id) or return
        last = @db.get(Sequel.lit("now() + INTERVAL '1 minute'"))
        while starts < last
          upto = @db.fetch(Sums::PAGE_ENDS, merchant_id:, starts:, ends: last, size: CHANGES).get(:created_at)
          ends = upto ? upto + Rational(1, 1_000_000) : last
          yield starts, ends
          starts = ends
        end
      end

      # One account at a time, see Rollup#first_day.
      def first(merchant_id)
        accounts = @db[Ledger::ACCOUNTS].where(owner_type: "merchant", owner_id: merchant_id).select_map(:id)
        accounts.filter_map { @db[Ledger::POSTINGS].where(ledger_account_id: it).order(:created_at).get(:created_at) }.min
      end
    end
  end
end
