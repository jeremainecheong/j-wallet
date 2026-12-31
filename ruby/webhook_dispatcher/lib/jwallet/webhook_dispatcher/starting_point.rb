# frozen_string_literal: true

module Jwallet
  module WebhookDispatcher
    # Where in the queue to start looking for due deliveries.
    #
    # The queue is an index ordered by when each delivery is due. CockroachDB
    # keeps an entry for ten minutes after it left, and whoever starts at the
    # front walks over all of them: after a rush of 20,000 webhooks each
    # look took 12 ms and found nothing, and more workers only looked more often.
    # So a worker starts where it last found something.
    #
    # That is a shortcut and not the truth. A delivery can appear behind it: its
    # transaction took long to commit, or the worker that had it locked died.
    # So every LOOK_BACK seconds a worker forgets it and looks from the front.
    class StartingPoint
      LOOK_BACK = 2
      # Deliveries are timed when their transaction starts, so they can appear a little out of order.
      SLACK = 1

      def initialize(clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
        @clock = clock
        @found = {}
        @forget_at = 0
      end

      # The time to start at, or nil for the front. What was found while some
      # endpoints were passed over says nothing about theirs, so it only helps
      # when those are passed over again.
      def for(passed_over)
        if @clock.call >= @forget_at
          @found.clear
          @forget_at = @clock.call + LOOK_BACK
        end
        passed_over = passed_over.to_set
        @found.filter_map { |others, at| at if others <= passed_over }.max
      end

      # due_times: when the deliveries just claimed were due. They are claimed in that order, so nothing is
      # left before the last of them, but for what is locked or not there yet.
      def found(passed_over, due_times)
        @found[passed_over.to_set] = due_times.max - SLACK if due_times.any?
      end
    end
  end
end
