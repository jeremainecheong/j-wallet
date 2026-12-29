# frozen_string_literal: true

module Jwallet
  module Demo
    # Fraud checks for a history that was written without them: every payment,
    # top-up, transfer and payout is scored as it was at the time and kept, so
    # the first live one already has a past to be compared with.
    class Watch
      def initialize(admin, log: ->(message) { warn message })
        @admin = admin
        @log = log
      end

      def look_back
        scored = Risk::Replay.new(@admin, places: true).call(attacks: false).scored
        Risk::Replay.keep(@admin, scored)
        stopped = scored.count(&:felt?)
        @log.call("demo: fraud checks looked back at #{scored.size} events and would have stopped #{stopped}")
      end
    end
  end
end
