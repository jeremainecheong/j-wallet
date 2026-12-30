# frozen_string_literal: true

module Jwallet
  module Demo
    # A limit that allows a few at once and then a steady trickle: a bucket of
    # tokens, one taken per use, refilled at a fixed pace. As in "Scaling your
    # API with rate limiters" (Stripe, 2017), except that one process here
    # needs no Redis to share the count.
    class TokenBucket
      # holds: how many it holds when full. every: seconds for one to come back.
      def initialize(holds:, every:, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
        @holds = holds
        @every = every.to_f
        @clock = clock
        @left = {}
        @lock = Mutex.new
      end

      # Seconds until the next one, 0 when there is one now.
      def wait(key) = @lock.synchronize { seconds(level(key)) }

      # Takes one. Returns 0, or the seconds to wait when there is none.
      def take(key)
        @lock.synchronize do
          tokens = level(key)
          next seconds(tokens) if tokens < 1

          forget_full
          @left[key] = [tokens - 1, @clock.call]
          0
        end
      end

      def size = @lock.synchronize { @left.size }

      private

      def level(key)
        tokens, since = @left[key]
        tokens ? [tokens + ((@clock.call - since) / @every), @holds].min : @holds
      end

      def seconds(tokens) = tokens >= 1 ? 0 : ((1 - tokens) * @every).ceil

      # A full bucket is the same as none, so memory holds only recent visitors.
      def forget_full = @left.delete_if { |key, _| level(key) >= @holds }
    end
  end
end
