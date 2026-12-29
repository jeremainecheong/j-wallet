# frozen_string_literal: true

module Risk
  # Stops asking for a few seconds once checks keep failing, so that payments
  # do not each wait for the same timeout. The first check after the pause
  # tries again.
  class Breaker
    class Open < StandardError; end

    FAILURES = 5
    PAUSE = 5

    def initialize(clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
      @clock = clock
      @lock = Mutex.new
      @failures = 0
      @open_until = 0
    end

    def run
      raise Open, "checks are paused" if @clock.call < @open_until

      result = yield
      @failures = 0 unless @failures.zero?
      result
    rescue Open
      raise
    rescue StandardError
      @lock.synchronize do
        @failures += 1
        @open_until = @clock.call + PAUSE if @failures >= FAILURES
      end
      raise
    end
  end
end
