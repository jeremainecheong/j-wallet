# frozen_string_literal: true

module Jwallet
  module Demo
    # The bursts of one world: opens the twelve wallets, lets one burst run at
    # a time, and says no to more than a small server can carry. Three limits,
    # each for a different reason:
    #
    #   one at a time     so there is only ever one burst's worth of load
    #   per visitor       so nobody keeps the button to themselves
    #   for everybody     so a busy day cannot fill the disk
    #
    # Past them the page still shows the latest burst.
    class Bursts
      VISITOR = { holds: 4, every: 60 }.freeze
      EVERYBODY = { holds: 20, every: 150 }.freeze
      KEEP = 5
      # What the database gives these connections: whatever the others leave over.
      LAST_IN_LINE = "SET default_transaction_quality_of_service = 'background'"

      Refused = Data.define(:why, :wait, :id)

      def self.connect(most: most_at_once)
        # A payment sent twice at once needs two connections.
        Jwallet::Shared::Db.connect(max_connections: most * 2, connect_sqls: [LAST_IN_LINE])
      end

      def self.most_at_once = Integer(ENV.fetch("DEMO_BURST_AT_ONCE", "8"))

      # bystander: a wallet the bursts never touch, read to hear how others are doing.
      def initialize(db:, onlooker:, bystander:, shared: Demo.shared?, most: Bursts.most_at_once, log: ->(line) { puts line })
        @db = db
        @onlooker = onlooker
        @bystander = bystander
        @most = most
        @log = log
        @visitors = TokenBucket.new(**VISITOR) if shared
        @everybody = TokenBucket.new(**EVERYBODY) if shared
        @lock = Mutex.new
        @recent = []
        @count = { bursts: 0, payments: 0, right: 0 }
        @busy = true
      end

      # Opens the wallets and fires one by itself, so there is something to see from the start.
      def open
        @thread = Thread.new do
          @people = Burst::People.open(@onlooker)
          @people.settle_up
          play(burst(250, "none", fired_by: "server"))
        rescue StandardError => e
          @log.call("demo bursts: #{e.class}: #{e.message}") # stays busy: the page says so
        end
      end

      # The new Burst, or Refused.
      def fire(size:, trouble:, visitor:)
        @lock.synchronize do
          return Refused.new(why: "busy", wait: 0, id: @recent.last&.id) if @busy

          wait = @visitors&.wait(visitor).to_i
          return Refused.new(why: "visitor", wait:, id: nil) if wait.positive?

          wait = @everybody&.take(:all).to_i
          return Refused.new(why: "everybody", wait:, id: nil) if wait.positive?

          @visitors&.take(visitor)
          burst(size, trouble).tap { |fired| @thread = Thread.new { play(fired) } }
        end
      end

      # How one burst is getting on, the latest unless told which, and how all of them went.
      def look(id: nil, answers: 0, samples: 0)
        found = @recent.find { it.id == id }
        answers = samples = 0 unless found
        found ||= @recent.last
        { ready: !@busy, people: Burst::People::NAMES, opening: Burst::People::OPENING, total: Burst::People::TOTAL,
          sizes: Burst::Plan::SIZES, so_far: @count, burst: found&.progress(answers:, samples:) }
      end

      # Lets the one that is running finish.
      def stop
        @lock.synchronize { @stopped = @busy = true }
        @thread&.join(Burst::LONGEST + 10)
        @db.disconnect
      end

      private

      def burst(size, trouble, fired_by: "visitor")
        @busy = true
        fired = Burst.new(db: @db, onlooker: @onlooker, people: @people, bystander: @bystander, size:, trouble:, fired_by:,
                          most: @most, log: @log)
        @recent = [*@recent, fired].last(KEEP)
        fired
      end

      def play(fired)
        fired.run
        @count = { bursts: @count[:bursts] + 1, payments: @count[:payments] + fired.paid,
                   right: @count[:right] + (fired.right? ? 1 : 0) }
        @people.settle_up
      rescue StandardError => e
        @log.call("demo bursts: #{e.class}: #{e.message}") # the next burst starts a little uneven
      ensure
        @lock.synchronize { @busy = false } unless @stopped
      end
    end
  end
end
