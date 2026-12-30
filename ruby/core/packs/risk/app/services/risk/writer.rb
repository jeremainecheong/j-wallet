# frozen_string_literal: true

require "json"
require "time"

module Risk
  # Saves checks after the request has been answered, so keeping them costs a
  # payment nothing. One thread writes everything that has gathered in one
  # statement. When it cannot keep up, checks are dropped and counted: a lost
  # row makes a later score slightly worse, a full memory stops the shop.
  module Writer
    ASSESSMENTS = Sequel[:risk][:assessments]
    BULK = Jwallet::Shared::Bulk
    COLUMNS = {
      id: "UUID", operation: "STRING", action: "STRING", enforced: "BOOL", degraded: "BOOL", score: "INT2", reasons: "JSONB",
      signals: "JSONB", amount: "INT8", currency: "STRING", buyer_id: "UUID", merchant_id: "UUID", counterparty_id: "UUID",
      order_id: "UUID", reference_id: "UUID", card_key: "STRING", address_key: "STRING", device_key: "STRING",
      sale_id: "UUID", created_at: "TIMESTAMPTZ"
    }.freeze
    # What the indexes that outcomes are found by leave out: most checks, and nothing ever becomes of them.
    HAS_OUTCOME = Sequel.lit("operation <> 'wallet_payment'").freeze
    MOST_WAITING = 10_000
    BATCH = 200
    # How long to let checks gather. Writing eight at once costs the database
    # little more than writing one, and a thief needs longer for the next card.
    GATHER = 0.1

    @lock = Mutex.new
    @jobs = Thread::SizedQueue.new(MOST_WAITING)

    class << self
      def assessment(row) = push([:row, row])
      def outcome(reference_id, outcome) = push([:outcome, { reference_id: }, outcome])
      def order_outcome(order_id, outcome) = push([:outcome, { order_id: }, outcome])
      def device(buyer_id, device_key) = push([:device, buyer_id, device_key])

      # Now, in this thread.
      def save(*rows, db: Db.connection)
        return if rows.empty?

        BULK.run_together(db, ["#{BULK.insert_sql(db, ASSESSMENTS, COLUMNS, rows.map { values(it) })} ON CONFLICT DO NOTHING"])
      end

      # Waits until everything pushed so far is written.
      def flush(timeout: 5)
        return unless @thread&.alive?

        done = Thread::Queue.new
        @jobs.push([:flushed, done])
        done.pop(timeout:)
      end

      private

      def push(job)
        start unless @thread&.alive?
        @jobs.push(job, true)
        nil
      rescue ThreadError
        Risk.observer.unsaved(1)
        nil
      end

      def start
        @lock.synchronize do
          next if @thread&.alive?

          at_exit { flush } unless @thread
          @thread = Thread.new { loop { write(take) } }
          @thread.name = "risk-writer"
        end
      end

      def take
        batch = [@jobs.pop]
        sleep(GATHER) unless batch.first.first == :flushed || @jobs.size >= BATCH
        batch << @jobs.pop while batch.size < BATCH && !@jobs.empty?
        batch
      end

      # In order, because an outcome follows the check it belongs to.
      def write(batch)
        batch.chunk_while { |a, b| a.first == :row && b.first == :row }.each do |jobs|
          kind, *rest = jobs.first
          case kind
          when :row then try(jobs.size) { save(*jobs.map(&:last)) }
          when :outcome then try(1) { Db.connection[ASSESSMENTS].where(rest.first).where(HAS_OUTCOME).update(outcome: rest.last) }
          when :device then try(1) { Devices.note(Db.connection, *rest) }
          when :flushed then rest.first.push(true)
          end
        end
      end

      # A failed write is tried once more: most are a conflict or a connection
      # that was cut.
      def try(count)
        attempts = 0
        begin
          yield
        rescue StandardError
          attempts += 1
          retry if attempts < 2
          Risk.observer.unsaved(count)
        end
      end

      def values(row)
        row.merge(reasons: JSON.generate(row[:reasons]), signals: JSON.generate(row[:signals]),
                  created_at: row[:created_at].iso8601(6)).values_at(*COLUMNS.keys)
      end
    end
  end
end
