# frozen_string_literal: true

module Reports
  # The reports' copy of the ledger in ClickHouse, a database made for adding up
  # many rows (docs/architecture/0031). Off without CLICKHOUSE_URL.
  #
  #   Feed     follows the ledger through Kafka and writes what happens
  #   Loader   brings in what happened before
  #   Audit    compares the two, shop by shop, and has a shop that differs loaded again
  #   Snapshot answers for a shop as of now: ClickHouse up to a moment, the ledger after it
  module Analytics
    # Bump when Sums or Store changes what a row means: everything is loaded again into new tables.
    VERSION = 1
    # A reader waits this long, and then gets its report from CockroachDB.
    ANSWER_SECONDS = 3
    # How long to leave ClickHouse alone after it failed.
    REST_SECONDS = 5.0

    # Hears where each report came from: clickhouse, or ledger and why.
    module Silent
      module_function

      def answered(_source, _reason = nil) = nil
    end

    @observer = Silent
    # nil when reports come from the ledger only.
    @client = nil
    @rests_until = 0.0

    class << self
      attr_accessor :observer, :client

      # Reports of this process come from the ClickHouse in CLICKHOUSE_URL, if there is one.
      def use_clickhouse = @client = Client.from_env&.with(seconds: ANSWER_SECONDS)

      # Runs the block with a Snapshot and returns what it returns, or nil when
      # the report has to come from the ledger: nobody ever waits for, or sees, a ClickHouse
      # that is away, behind or wrong.
      def answer(db, merchant_id)
        return unless client
        return ledger("resting") if clock < @rests_until

        snapshot = Snapshot.open(db, client, merchant_id) or return ledger("behind")
        yield(snapshot).tap { observer.answered("clickhouse") }
      rescue Client::Failed
        @rests_until = clock + REST_SECONDS
        ledger("failed")
      rescue DoesNotAddUp, Journal::DoesNotBalance
        ledger("differs")
      end

      private

      def ledger(reason)
        observer.answered("ledger", reason)
        nil
      end

      def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
