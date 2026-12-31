# frozen_string_literal: true

module Features
  # The switches as this process knows them. A thread looks for changes twice a
  # second over a database connection of its own, so that a switch still works
  # while payments queue for the others. When the database does not answer, the
  # last known switches stay in force: trouble there must not turn features on
  # or off.
  #
  # Without the thread (command line tools, specs) whoever asks looks first.
  module Live
    EVERY = 0.5
    STATEMENT_TIMEOUT_MS = 2_000
    # One statement, so that what it returns belongs together.
    ALL_SQL = <<~SQL
      SELECT (SELECT value FROM features.stamp WHERE id = 1) AS stamp,
             (SELECT jsonb_agg(jsonb_build_array(key, stopped, percentage, version)) FROM features.switches)::STRING AS switches,
             (SELECT jsonb_agg(jsonb_build_array(key, merchant_id, enabled)) FROM features.shops)::STRING AS shops
    SQL

    @lock = Mutex.new
    @snapshot = nil
    @thread = nil
    @read_at = nil

    class << self
      attr_writer :db

      # Reads the switches and keeps them fresh from then on. Called by the
      # server before it takes requests.
      def watch!
        refresh_quietly
        return if @thread

        @thread = Thread.new do
          Thread.current.name = "features"
          loop do
            sleep(EVERY)
            refresh_quietly
          end
        end
      end

      # Raises only when the switches were never read: then nothing is known,
      # and guessing could turn on what somebody turned off.
      def snapshot
        return @snapshot if @snapshot && (@thread&.alive? || now - @read_at < EVERY)

        @snapshot ? refresh_quietly : refresh
        @snapshot
      end

      # Looks for changes now.
      def refresh
        @lock.synchronize do
          stamp = db[STAMP].where(id: 1).get(:value)
          take(db.fetch(ALL_SQL).first) if @snapshot.nil? || @snapshot.stamp != stamp
          @read_at = now
        end
        Features.observer.read
      end

      # Apart from the connections that payments use.
      def db
        @db ||= Jwallet::Shared::Db.connect(max_connections: 2, pool_timeout: 1,
                                            connect_sqls: ["SET statement_timeout = #{STATEMENT_TIMEOUT_MS}"])
      end

      private

      def refresh_quietly
        refresh
      rescue Sequel::Error => e
        # Whoever asks next does not wait for the same trouble again.
        @read_at = now if @snapshot
        Features.observer.failed(e)
      end

      def take(row)
        before = @snapshot
        @snapshot = Snapshot.parse(**row)
        Watch.forget(@snapshot.turned_on_since(before)) if before
      end

      def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
