# frozen_string_literal: true

module Reports
  module Analytics
    # Copies every journal that concerns a shop into ClickHouse, as it is committed.
    #
    # A message only names a journal; what it did is read from the ledger, so a
    # message that comes twice or late does no harm. The rows are written first
    # and the position after, so a crash in between means reading some of the
    # topic again, and never leaving something out.
    class Feed
      MOST = 1_000
      WAIT_MS = 500
      # How often to see whether the changefeed still runs and the epoch is still ours.
      LOOK_AROUND = 10.0

      # on_progress is called with the moment that everything is in up to, in nanoseconds.
      def initialize(db, client:, brokers:, log:, on_progress: ->(_) {})
        @db = db
        @client = client
        @topic = Topic.new(brokers)
        @log = log
        @on_progress = on_progress
      end

      def stop = @stopping = true

      # Until stop, or until it should be run again from the top: after a new start, or when a
      # newer version has taken over. Raises when a server is away.
      def run
        store = prepare or return
        @topic.open(Epoch.positions(@db, store.epoch))
        looked = clock
        until @stopping
          pass(store) or return @log.info(event: "reports_feed.replaced", epoch: store.epoch)
          next if clock - looked < LOOK_AROUND

          looked = clock
          look_around(store)
        end
      rescue Topic::Gap => e
        start_over(e.message)
      ensure
        @topic.close
      end

      # A new epoch: ClickHouse is filled again, from the ledger. Until a shop's
      # past is in, its reports come from CockroachDB.
      def start_over(reason)
        keep_filled(nil)
        ends = nil
        sleep(0.5) until @stopping || (ends = @topic.ends)
        return unless ends

        epoch = Epoch.start(@db, ends, reason: reason[0, 500]) { Store.new(@client, it).create }
        @log.warn(event: "reports_feed.started_over", epoch:, reason:)
        epoch
      end

      private

      # The store to write to, or nil when stopped or when a newer version of us is at it.
      def prepare
        newest = Epoch.newest(@db)
        if newest && newest[:version] > VERSION
          @log.info(event: "reports_feed.idle", message: "a newer version fills ClickHouse")
          return
        end
        store = newest && Store.new(@client, newest[:epoch])
        return store_of(start_over(empty(newest))) if store.nil? || newest[:version] < VERSION || !store.there?

        keep_filled(Epoch.resolved(@db, store.epoch))
        store.tap(&:drop_others)
      end

      def empty(newest)
        if newest.nil? then "the first start"
        elsif newest[:version] < VERSION then "version #{VERSION} counts differently from #{newest[:version]}"
        else "ClickHouse has lost its tables"
        end
      end

      def store_of(epoch) = epoch && Store.new(@client, epoch).tap(&:drop_others)

      # False when another start has taken over.
      def pass(store)
        ids, reached = @topic.read(timeout_ms: WAIT_MS, most: MOST)
        made = Epoch.now(@db).to_i
        store.write(Rows.of_journals(@db, ids, made:)) if ids.any?
        return true if reached.empty?

        moment = reached.values.filter_map(&:last).map(&:to_i).max
        Epoch.reach(@db, store.epoch, reached).tap { @on_progress.call(moment) if it && moment }
      end

      def look_around(store)
        raise Topic::Gap, "ClickHouse has lost its tables" unless store.there?

        keep_filled(Epoch.resolved(@db, store.epoch))
        parts = @topic.partitions
        raise Topic::Gap, "the topic has other partitions than before" if parts && parts.size != Epoch.positions(@db,
                                                                                                                 store.epoch).size
      end

      def keep_filled(cursor)
        Topic.keep_filled(@db, cursor) { @log.warn(event: "reports_feed.changefeed_created", cursor:) }
      end

      def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
