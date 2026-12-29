# frozen_string_literal: true

module Jwallet
  module Demo
    # A day at the counters, as [time, lane, work] items for the Builder: opening a place, who comes and goes, closing the tills.
    class CounterDays
      def initialize(actions, script)
        @counter = actions.counter
        @crew = actions.counter.crew
        @script = script
      end

      def openings(day)
        places = @script.places_opening(day).map { |place| [@script.time(day, 7, 58), shop, -> { @crew.open(place) }] }
        places << [@script.time(day, 7, 56), shop, -> { @counter.open }] if @script.till_opens?(day)
        places
      end

      def shifts(day)
        @script.shifts(day).flat_map do |shift|
          leaves = [shift.to, "crew", -> { @crew.clock_out(shift) }] if shift.to
          [[shift.from, "crew", -> { @crew.clock_in(shift) }], leaves].compact
        end
      end

      # Run once everybody has paid. Today's tills are still open.
      def closings(day)
        return [] if day == @script.days

        last = @script.shifts(day).group_by { |shift| [shift.place, shift.till] }.values.map(&:last)
        last.map { |shift| [@script.time(day, *Rota::CLOSING), "crew", -> { @crew.close(shift) }] }
      end

      private

      def shop = Catalog::TILL.shop
    end
  end
end
