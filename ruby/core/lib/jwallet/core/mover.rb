# frozen_string_literal: true

require "jwallet/telemetry"

module Jwallet
  module Core
    # The loop of bin/mover: one caretaker for each shop that is or should be
    # on another cluster, and a sweep that finishes payments and refunds a
    # stopped core left between the two.
    class Mover
      TICK = 0.1
      SWEEP_EVERY = 10

      def initialize(home, step: ->(_name) {})
        @home = home
        @step = step
        @caretakers = {}
        @swept_at = 0
      end

      def run
        until @stopping
          tick
          sleep(TICK)
        end
      ensure
        @caretakers.each_value(&:stop)
      end

      def stop = @stopping = true

      def tick
        Placement.status(@home).each { look_after(it) }
        sweep
      rescue Sequel::Error, PG::Error, Jwallet::Shared::Db::RetriesExhausted => e
        # A database that is away for a moment. Nothing is lost by waiting.
        say("mover.waiting", error: e.class.name, message: e.message.lines.first&.strip)
        sleep(1)
      end

      private

      def look_after(shop)
        id = shop[:merchant_id]
        caretaker = @caretakers[id] ||= Placement.caretaker(@home, id, cluster: shop[:cluster], say: method(:say), step: @step)
        caretaker.tick(shop[:wanted])
      rescue Placement::Overtaken => e
        say("mover.overtaken", merchant_id: id, message: e.message)
      end

      def sweep
        now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        return if now - @swept_at < SWEEP_EVERY

        @swept_at = now
        Placement.sweep(@home)
      end

      def say(event, **facts) = Telemetry.logger.info(event:, **facts)
    end
  end
end
