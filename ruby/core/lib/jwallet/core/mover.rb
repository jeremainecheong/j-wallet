# frozen_string_literal: true

require "jwallet/telemetry"
require_relative "database_load"

module Jwallet
  module Core
    # The loop of bin/mover: one caretaker for each shop that is or should be
    # on another cluster, and a sweep that finishes payments and refunds a
    # stopped core left between the two. With cells, one mover for each, and
    # keeper sends shops away while the cell is too busy.
    class Mover
      TICK = 0.1
      SWEEP_EVERY = 10

      # keep: whether to move shops by itself.
      def initialize(home, step: ->(_name) {}, keep: ENV["CELL_BALANCE"] == "on")
        @home = home
        @keeper = Placement.keeper(home, busy: DatabaseLoad.new, say: method(:say)) if keep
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
        shops = Placement.wanted(@home)
        (@caretakers.keys - shops.map { it[:merchant_id] }).each { @caretakers.delete(it).stop }
        shops.each { look_after(it) }
        @keeper&.tick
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
      rescue Placement::Unreachable => e
        # The other cell. Shops that have nothing to do with it go on.
        say("mover.cell_down", merchant_id: id, message: e.message)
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
