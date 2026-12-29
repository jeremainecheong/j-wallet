# frozen_string_literal: true

module Jwallet
  module Demo
    # The last few minutes before the visitor arrives: Ines's wallet ends on
    # the balance the landing page shows, thanks to a top-up and to Maya.
    class Finale
      BALANCE = 1_284_60
      LAST_GIFT = 15_00..75_00

      def initialize(actions, ends_at)
        @actions = actions
        @ends_at = ends_at
      end

      def play
        ines = Catalog::INES
        maya = Catalog::MAYA
        Timeline.at(Time.at(@ends_at - 900)) do
          short = BALANCE - @actions.balance(ines)
          if short > LAST_GIFT.max
            @actions.top_up(ines, (short - 2000).floor(-3))
          elsif short < LAST_GIFT.min
            @actions.send_money(ines, maya, (2500 - short).ceil(-2))
          end
          Timeline.pass(400)
          gift = BALANCE - @actions.balance(ines)
          @actions.top_up(maya, 100_00) if @actions.balance(maya) < gift
          Timeline.pass(120)
          @actions.send_money(maya, ines, gift)
        end
      end
    end
  end
end
