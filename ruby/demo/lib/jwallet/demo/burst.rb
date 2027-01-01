# frozen_string_literal: true

require "json"

module Jwallet
  module Demo
    # A few hundred payments at once, fired by a visitor to /demo/engine and
    # watched as they happen. Each is an ordinary transfer: the same code, the
    # same fraud check and limits, the same database as the app's own, with
    # nothing skipped. They run in this process rather than in core, so that
    # visitors' own payments never wait in line behind them.
    class Burst
      # Longest a burst may take. What has not been sent by then never is. A server with two cores needs half of it for 500.
      LONGEST = 45.0
      TRIES = 5
      BACKOFF = 0.03
      # Answers, as opposed to something having gone wrong.
      DECLINED = [Ledger::InsufficientFunds].freeze

      # at: ms into the burst when the answer came. took: ms from the first copy sent to the answer.
      Answer = Data.define(:number, :from, :to, :amount, :at, :took, :copies, :result)

      # Counts what CockroachDB asked to have run again, for the thread that ran it.
      module Again
        KEY = :jwallet_demo_again

        module_function

        def transaction = yield
        def retried(_attempt) = Thread.current[KEY] = count + 1
        def exhausted = nil
        def count = Thread.current[KEY].to_i
      end

      # The value that this share of a sorted list is at or below, exactly: nothing is estimated.
      def self.percentile(sorted, share) = sorted[[(sorted.size * share).ceil - 1, 0].max]&.round(1)

      attr_reader :id, :size, :trouble, :state, :proof

      # db: the burst's own connections. onlooker: ordinary ones, as other people's requests have.
      # fired_by: "visitor" or "server".
      def initialize(db:, onlooker:, people:, bystander:, size:, trouble:, fired_by: "visitor", most: 8,
                     rng: Random.new, log: ->(line) { puts line })
        @id = SecureRandom.alphanumeric(10)
        @db = db
        @onlooker = onlooker
        @people = people
        @size = size
        @trouble = trouble
        @fired_by = fired_by
        @most = most
        @rng = rng
        @log = log
        @bystander = bystander
        @lock = Mutex.new
        @answers = []
        @calls = []
        @told = {}
        @mixed_up = 0
        @again = 0
        @state = "running"
      end

      def run
        plan = Plan.draw(@size, @trouble, rng: @rng)
        since = @onlooker.get(Sequel.lit("clock_timestamp()"))
        @pace = Pace.new(most: @most, usual: Watcher.usual(@onlooker, @bystander))
        @fired_at = Time.now
        @started = now
        @watcher = Watcher.new(@onlooker, @people, pace: @pace, bystander: @bystander, clock: -> { ms })
        @watcher.run
        send_all(plan)
        @lasted = @answers.map(&:at).max.to_i
        @watcher.finish
        @state = "checking"
        seen = { lowest: @watcher.lowest, snapshots: @watcher.samples.size }
        @proof = Proof.new(@onlooker, @people, paid:, told: @told, since:, **seen).call
        @state = "done"
        @log.call(canonical_line)
      rescue StandardError => e
        @watcher&.finish
        @state = "failed"
        @log.call("demo burst: #{e.class}: #{e.message}")
      end

      def over? = %w[done failed].include?(@state)

      # Everything after what the caller has seen: answers and samples, and the figures so far.
      def progress(answers: 0, samples: 0)
        seen = @lock.synchronize { @answers.drop(answers) }
        looks = @watcher ? @watcher.samples.drop(samples) : []
        { id:, size:, trouble:, state:, fired_by: @fired_by, fired_at: @fired_at.to_i, elapsed: over? ? @lasted : ms,
          **pace, answers: seen.map { it.to_h.values }, samples: looks.map { it.to_h.values },
          figures:, proof: @proof&.map(&:to_h), line: @line }
      end

      def paid = @lock.synchronize { @answers.count { it.result == "paid" } }
      def right? = @state == "done" && @mixed_up.zero? && @proof.all?(&:ok)

      private

      def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      def ms = @started ? ((now - @started) * 1000).round : 0

      # What the burst is held to, once that is known.
      def pace = { most_at_once: @most, usual: @pace&.usual&.round(1), bearable: @pace&.bearable&.round(1) }

      def send_all(plan)
        waiting = Queue.new(plan).close
        workers = Array.new(@most) do
          Thread.new do
            Thread.current.report_on_exception = false
            while (payment = waiting.pop)
              break if ms > LONGEST * 1000

              @pace.pass { settle(payment) }
            end
          end
        end
        workers.each(&:value)
      end

      # One payment, sent as often as it takes to hear back.
      def settle(payment)
        key = "burst-#{id}-#{payment.number}"
        sent = now
        heard = payment.twice ? both(payment, key) : [ask(payment, key)]
        copies = heard.size
        while copies <= payment.lost
          sleep(rand * BACKOFF * (2**copies))
          heard << ask(payment, key)
          copies += 1
        end
        note(payment, heard, took: (now - sent) * 1000)
      end

      # Two copies of the same request at the same moment.
      def both(payment, key)
        twin = Thread.new { ask(payment, key) }
        [ask(payment, key), twin.value]
      end

      # Returns {"transfer_id", "journal_id"}, or :declined, or :failed when nobody can say.
      def ask(payment, key)
        tries = 0
        again = Again.count
        started = now
        begin
          tries += 1
          @people.pay(@db, payment.from, payment.to, payment.amount, key:)
        rescue *DECLINED
          :declined
        rescue Jwallet::Shared::Db::RetriesExhausted, Sequel::DatabaseError
          return :failed if tries >= TRIES

          sleep(rand * BACKOFF * (2**tries))
          retry
        end.tap { count(now - started, Again.count - again) }
      end

      def count(seconds, again)
        @lock.synchronize do
          @calls << (seconds * 1000)
          @again += again
        end
      end

      def note(payment, heard, took:)
        @lock.synchronize do
          given = heard - [:failed]
          # Every copy of a request must have been given the same answer.
          @mixed_up += 1 if given.uniq.size > 1
          given.grep(Hash).each { @told[it["transfer_id"]] = it["journal_id"] }
          result = given.last.is_a?(Hash) ? "paid" : (given.last || :failed).to_s
          who = payment.to_h.slice(:number, :from, :to, :amount)
          @answers << Answer.new(**who, at: ms, took: took.round(1), copies: heard.size, result:)
        end
      end

      def figures
        answers, calls, again, mixed_up = @lock.synchronize { [@answers.dup, @calls.sort, @again, @mixed_up] }
        paid = answers.count { it.result == "paid" }
        seconds = (answers.last&.at || 0) / 1000.0
        { sent: calls.size, paid:, declined: answers.count { it.result == "declined" },
          failed: answers.count { it.result == "failed" }, moved: answers.sum { it.result == "paid" ? it.amount : 0 },
          repeats: answers.sum { it.copies - 1 }, mixed_up:, run_again: again, slowed: @pace&.slowed.to_i,
          per_second: seconds.positive? ? (paid / seconds).round(1) : 0,
          median: Burst.percentile(calls, 0.5), p95: Burst.percentile(calls, 0.95), p99: Burst.percentile(calls, 0.99),
          slowest: calls.last&.round(1) }
      end

      # The whole burst in one log line, as in "Fast and flexible observability with canonical log lines" (Stripe, 2019).
      def canonical_line
        facts = { size:, trouble:, fired_by: @fired_by, duration_ms: @lasted, **figures,
                  snapshots: @watcher.samples.size, checks: @proof.size, checks_ok: @proof.count(&:ok) }
        @line = "canonical-burst-line id=#{id} #{facts.map { |name, value| "#{name}=#{value}" }.join(' ')}"
      end
    end
  end
end
