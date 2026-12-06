# frozen_string_literal: true

module Jwallet
  module WebhookDispatcher
    # Exponential backoff between attempts, capped, with jitter that keeps at
    # least half the delay so a burst of failures to one merchant spreads out
    # without retrying immediately. The defaults (20 attempts, 1 minute
    # doubling to a 6 hour cap) keep trying for about 3 days.
    RetryPolicy = Data.define(:max_attempts, :base_delay, :max_delay) do
      def initialize(max_attempts: 20, base_delay: 60.0, max_delay: 21_600.0)
        raise ArgumentError, "max_attempts must be at least 1" unless max_attempts >= 1

        super
      end

      def exhausted?(attempts) = attempts >= max_attempts

      # Seconds to wait after the given (1-based) failed attempt.
      def delay_after(attempt, random: Random)
        raw = [base_delay * (2**(attempt - 1)), max_delay].min
        raw * (0.5 + (random.rand * 0.5))
      end
    end
  end
end
