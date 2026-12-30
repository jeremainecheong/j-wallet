# frozen_string_literal: true

require "json"

module Risk
  # Saves checks after the request has been answered, so keeping them costs a
  # payment nothing. One thread writes everything that has gathered in one
  # statement. When it cannot keep up, checks are dropped and counted: a lost
  # row makes a later score slightly worse, a full memory stops the shop.
  module Writer
    ASSESSMENTS = Sequel[:risk][:assessments]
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
        db[ASSESSMENTS].insert_conflict.multi_insert(rows.map { columns(it) })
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
          when :outcome then try(1) { Db.connection[ASSESSMENTS].where(rest.first).update(outcome: rest.last) }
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

      def columns(row)
        row.merge(reasons: json(row[:reasons]), signals: json(row[:signals]))
      end

      def json(value) = Sequel.cast(JSON.generate(value), :jsonb)
    end
  end
end
