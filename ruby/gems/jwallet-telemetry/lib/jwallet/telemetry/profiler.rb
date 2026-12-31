# frozen_string_literal: true

module Jwallet
  module Telemetry
    # Which lines of code use the processor, all the time and not only when
    # somebody is looking. A thread of its own reads what Ruby is running 19
    # times a second and sends the counts to Pyroscope every ten seconds. It
    # reads the process's memory from outside Ruby, so it neither stops the
    # program nor waits for its global lock.
    #
    # Without PYROSCOPE_SERVER_ADDRESS nothing is loaded.
    #
    # What it sees: whichever thread holds Ruby's lock. Work that C code does
    # after letting go of the lock is not in the picture.
    #
    # Pyroscope can also put tags on a request. We do not: calling it twice for
    # each one was a twentieth of core's time, and the name of the request is in
    # the stack anyway (Jwallet::Core::OrdersService#pay_with_wallet).
    module Profiler
      # A hundred times a second took a tenth of a busy core's processor time.
      # Not 20, so as not to keep step with work that runs on the second.
      RATE = 19

      class << self
        def start(service, address: ENV.fetch("PYROSCOPE_SERVER_ADDRESS", ""))
          return false if address.empty? || @on

          require "pyroscope"
          @on = Pyroscope.configure do |config|
            config.application_name = service
            config.server_address = address
            config.sample_rate = Integer(ENV.fetch("PROFILE_HZ", RATE))
            config.tags = version
            # The stack already names the controller.
            config.autoinstrument_rails = false
          end
          Telemetry.logger.warn(event: "profiler.refused") unless @on
          @on
        rescue LoadError, StandardError => e
          # A service without a profile is still a service.
          Telemetry.logger.warn(event: "profiler.failed", error: e.class.name)
          false
        end

        def on? = @on ? true : false

        def stop
          Pyroscope.stop if @on
          @on = false
        end

        private

        # So that two versions can be laid over each other.
        def version
          ENV.fetch("JWALLET_VERSION", "").then { it.match?(/\A[\w.-]+\z/) ? { "version" => it } : {} }
        end
      end
    end
  end
end
