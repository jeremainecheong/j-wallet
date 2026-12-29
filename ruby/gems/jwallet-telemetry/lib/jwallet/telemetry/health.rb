# frozen_string_literal: true

module Jwallet
  module Telemetry
    # Two different questions:
    #
    #   live?   Is this process stuck, so that restarting it would help? Only
    #           looks inside the process. A database outage is never a reason
    #           to restart every service at once.
    #   ready?  Can it do its job right now, dependencies included?
    module Health
      CHECK_TIMEOUT = 3

      @checks = {}
      @loops = {}
      @beats = {}

      class << self
        # A dependency check: the block returns truthy when the dependency answers.
        def check(name, &block) = @checks[name.to_s] = block

        # A background loop that must finish a pass at least every max_age
        # seconds; it calls Metrics.beat(name) after each one.
        def watch_loop(name, max_age:)
          @loops[name.to_s] = max_age
          beat(name)
        end

        def beat(name) = @beats[name.to_s] = monotonic

        def live
          @loops.to_h { |name, max_age| [name, monotonic - @beats.fetch(name) <= max_age ? "ok" : "stalled"] }
        end

        def ready
          live.merge(@checks.to_h { |name, check| [name, run(check)] })
        end

        def ok?(results) = results.each_value.all?("ok")

        def reset! = [@checks, @loops, @beats].each(&:clear)

        private

        # The error itself stays out of the answer: it can name hosts and users.
        # The checks bring their own deadlines; the join is a backstop.
        def run(check)
          thread = Thread.new { check.call ? "ok" : "failing" }
          thread.report_on_exception = false
          return thread.value if thread.join(CHECK_TIMEOUT)

          thread.kill
          "timeout"
        rescue StandardError
          "failing"
        end

        def monotonic = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end
    end
  end
end
