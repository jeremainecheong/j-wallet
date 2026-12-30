# frozen_string_literal: true

require "grpc"
require "jwallet/telemetry"
require_relative "../core"

module Jwallet
  module Core
    # Keeps a fifth of core's threads for work that cannot wait, such as paying.
    #
    # When every thread is taken, gRPC refuses whatever comes next, whoever it
    # is from. So lists and reports, which are the slow calls too, are refused a
    # little earlier: they may not use the last fifth. The caller's stub asks
    # again after a moment (CoreStub::RETRY).
    #
    # The idea is the "fleet usage load shedder" of Stripe's "Scaling your API
    # with rate limiters" (Paul Tarjan, 2017, https://stripe.com/blog/rate-limiters),
    # and so are three habits: lists come back a few at a time, or they would
    # all return at once and fill the threads again; CORE_RESERVE=observe
    # only counts what would be refused; and a mistake in here lets the call through.
    class Reserve < GRPC::ServerInterceptor
      SHARE = 0.2
      # Seconds from the last moment without room until every list is served again.
      BRING_BACK = 3.0
      CAN_WAIT = /\A(list_(?!saved_payment_methods)|find_customers|get_(sales_report|spending|statement|books|report_))/
      MODES = %w[on observe off].freeze

      def initialize(threads: Core.threads, mode: ENV.fetch("CORE_RESERVE", "on"),
                     clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }, dice: -> { rand })
        super()
        raise ArgumentError, "CORE_RESERVE must be one of #{MODES.join(', ')}" unless MODES.include?(mode)

        @open_to_all = (threads * (1 - SHARE)).floor
        @mode = mode
        @clock = clock
        @dice = dice
        @lock = Mutex.new
        @running = 0
        @full_at = -Float::INFINITY
      end

      def request_response(method: nil, **)
        running = @lock.synchronize { @running += 1 }
        turn_away(method) if @mode != "off" && refuse?(running, method&.name.to_s)
        yield
      ensure
        @lock.synchronize { @running -= 1 } if running
      end

      private

      def refuse?(running, name)
        now = @clock.call
        @full_at = now if running > @open_to_all
        return false unless CAN_WAIT.match?(name)

        since = now - @full_at
        since < BRING_BACK && @dice.call >= since / BRING_BACK
      rescue StandardError => e
        Telemetry.logger.error(event: "reserve.failed", error: e.class.name, message: e.message)
        false
      end

      def turn_away(method)
        Telemetry::Metrics::CORE_TURNED_AWAY.increment(labels: { rpc: method.name.to_s, mode: @mode })
        return if @mode == "observe"

        raise GRPC::Unavailable.new("core is busy and keeps its last threads for payments; try again in a moment",
                                    { "error-code" => "busy" })
      end
    end
  end
end
