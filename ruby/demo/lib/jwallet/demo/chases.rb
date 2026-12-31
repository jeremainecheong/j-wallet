# frozen_string_literal: true

module Jwallet
  module Demo
    # The chases visitors have started. Each leaves five customers and three transfers behind until the night, hence the limits.
    class Chases
      VISITOR = { holds: 4, every: 45 }.freeze
      EVERYBODY = { holds: 20, every: 60 }.freeze
      AT_ONCE = 3
      KEEP = 20

      def initialize(db:, shared: Demo.shared?, log: ->(message) { warn message }, make: Chase.method(:new))
        @db = db
        @log = log
        @make = make
        @visitors = TokenBucket.new(**VISITOR) if shared
        @everybody = TokenBucket.new(**EVERYBODY) if shared
        @lock = Mutex.new
        @chases = {}
        @threads = []
      end

      # A new Chase that is under way, or [who has had enough, seconds to wait].
      def start(visitor:)
        @lock.synchronize do
          refused = refusal(visitor)
          return refused if refused

          chase = @make.call(db: @db, log: @log)
          @chases[chase.id] = chase
          @chases.shift while @chases.size > KEEP
          @threads << Thread.new { chase.run }
          chase
        end
      end

      def look(id) = @lock.synchronize { @chases[id] }

      # Lets those that are running finish.
      def stop
        @lock.synchronize { @stopped = true }
        @threads.each { |thread| thread.join(Chase::PATIENCE + 10) }
      end

      private

      def refusal(visitor)
        @threads.select!(&:alive?)
        return ["everybody", 5] if @stopped || @threads.size >= AT_ONCE

        wait = @visitors&.wait(visitor).to_i
        return ["visitor", wait] if wait.positive?

        wait = @everybody&.take(:all).to_i
        return ["everybody", wait] if wait.positive?

        @visitors&.take(visitor)
        nil
      end
    end
  end
end
