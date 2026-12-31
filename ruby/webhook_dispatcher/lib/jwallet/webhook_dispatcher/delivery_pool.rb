# frozen_string_literal: true

module Jwallet
  module WebhookDispatcher
    # Threads that each send one claimed delivery at a time, and the count of
    # what they are busy with. One thread feeds the pool.
    class DeliveryPool
      def initialize(size:, &deliver)
        @size = size
        @queue = Queue.new
        @lock = Mutex.new
        @finished = ConditionVariable.new
        @in_flight = Hash.new(0) # endpoint id => deliveries pushed and not finished
        @threads = Array.new(size) { Thread.new { work(deliver) } }
      end

      def push(claim)
        @lock.synchronize { @in_flight[claim.endpoint_id] += 1 }
        @queue << claim
      end

      # Waits up to timeout seconds for free threads, at_least so many of them.
      # Returns how many are free.
      def wait_until_idle(timeout, at_least: 1)
        wanted = [at_least, @size].min
        give_up_at = now + timeout
        @lock.synchronize do
          @finished.wait(@lock, give_up_at - now) while idle < wanted && now < give_up_at
          idle
        end
      end

      # Endpoints that hold at least half of the threads.
      def busy_endpoints
        @lock.synchronize { @in_flight.select { |_, count| count * 2 >= @size }.keys }
      end

      # Finishes what was pushed, then ends the threads.
      def shutdown
        @queue.close
        @threads.each(&:join)
      end

      private

      def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      def idle = @size - @in_flight.each_value.sum

      def work(deliver)
        while (claim = @queue.pop)
          begin
            deliver.call(claim)
          ensure
            finish(claim)
          end
        end
      end

      def finish(claim)
        @lock.synchronize do
          remaining = @in_flight[claim.endpoint_id] -= 1
          @in_flight.delete(claim.endpoint_id) if remaining.zero?
          @finished.signal
        end
      end
    end
  end
end
