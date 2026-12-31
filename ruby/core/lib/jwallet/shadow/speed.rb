# frozen_string_literal: true

module Jwallet
  module Shadow
    # Whether a call became slower. A trial runs beside everything else on the machine, so one slow answer says
    # nothing, and neither do two medians. Both versions are always asked at the same moment, though, so what counts
    # is how often the new one was the slower of the two.
    class Speed
      # Slower by this share and by this many milliseconds at the median, over this many calls, in this share of them.
      SLOWER = { share: 1.5, ms: 10, calls: 30, pairs: 0.8 }.freeze

      def self.median(list) = list.empty? ? 0 : list.sort[list.size / 2].round(1)

      # again: { call => [[old ms, new ms], ...] } from Trial#time_again, which counts instead.
      def initialize(results, again: {})
        @results = results
        @pairs = results.group_by(&:rpc).transform_values { |list| list.map { [it.old_ms, it.new_ms] } }.merge(again)
      end

      def overall = medians(@results.map { [it.old_ms, it.new_ms] })
      def of(call) = medians(@pairs.fetch(call))

      def slower
        @slower ||= @pairs.keys.select { slower?(@pairs[it]) }.map { |call| { call:, **of(call) } }
      end

      private

      def slower?(pairs)
        old, new = medians(pairs).values
        return false if pairs.size < SLOWER[:calls] || new < old * SLOWER[:share] || new - old < SLOWER[:ms]

        pairs.count { |before, after| after > before * SLOWER[:share] } >= pairs.size * SLOWER[:pairs]
      end

      def medians(pairs) = { old: Speed.median(pairs.map(&:first)), new: Speed.median(pairs.map(&:last)) }
    end
  end
end
