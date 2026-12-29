# frozen_string_literal: true

module Jwallet
  module Mailer
    # Spaces calls evenly across threads, so a burst of receipts stays under
    # the provider's requests-per-second limit.
    class RateLimiter
      def initialize(per_second, clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }, sleeper: ->(s) { sleep(s) })
        @interval = 1.0 / per_second
        @clock = clock
        @sleeper = sleeper
        @mutex = Mutex.new
        @next_at = 0.0
      end

      def wait
        delay = @mutex.synchronize do
          now = @clock.call
          slot = [@next_at, now].max
          @next_at = slot + @interval
          slot - now
        end
        @sleeper.call(delay) if delay.positive?
      end
    end
  end
end
