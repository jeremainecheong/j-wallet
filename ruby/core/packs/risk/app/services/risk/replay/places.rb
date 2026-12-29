# frozen_string_literal: true

require "digest"

module Risk
  class Replay
    # Where people would have been, for history that did not note it. Made up,
    # and made hard on purpose: people change phones, use a second browser and
    # pay from a shop's own network along with everybody else there.
    class Places
      SECOND_BROWSER = 0.15 # of what somebody does
      OUT = 0.35

      def initialize(events, seed: 7)
        @seed = seed
        @from = events.first&.at.to_f
        @span = [events.last&.at.to_f - @from, 1].max
      end

      # { address_key:, device_key: } for one event.
      def of(event)
        row = event.row
        return {} if row[:operation] == "payout"
        return { address_key: "at:#{row[:merchant_id]}", device_key: "guest:#{event.reference_id}" } unless row[:buyer_id]

        dice = Random.new(number(event.reference_id))
        { address_key: dice.rand < OUT ? "at:#{row[:merchant_id] || 'town'}" : "home:#{row[:buyer_id]}",
          device_key: "#{row[:buyer_id]}:#{browser(row, dice)}" }
      end

      private

      # Everybody gets a new phone once.
      def browser(row, dice)
        return "laptop" if dice.rand < SECOND_BROWSER

        changed = @from + (@span * Random.new(number(row[:buyer_id])).rand)
        row[:at].to_f < changed ? "old phone" : "new phone"
      end

      def number(text) = Digest::SHA256.hexdigest("#{@seed}:#{text}")[0, 12].hex
    end
  end
end
