# frozen_string_literal: true

module Jwallet
  module Demo
    # Who works at which till, when. As pure as the script.
    module Rota
      # Someone at a till. to is nil while they are still there.
      Shift = Data.define(:place, :till, :seller, :from, :to) do
        def cover?(moment) = from <= moment && (to.nil? || to > moment)
        def stand = Stand.new(place: place.name, till:, seller:)
      end
      # Where a sale is made and by whom, by name.
      Stand = Data.define(:place, :till, :seller)

      # From and to, in minutes of the day; the second pair arrives while the first is still there.
      HOURS = [[345, 750], [720, 1125]].freeze
      CLOSING = [18, 30].freeze
      TODAY = 6 * 3600

      module_function

      # Two people a day at each till, a different pair every day.
      def shifts(script, place, day)
        spans = day == script.days ? today(script) : HOURS.map { |hours| hours.map { script.time(day, 0, it) } }
        dice = Random.new(day + place.name.sum)
        place.tills.each_with_index.flat_map do |till, t|
          spans.each_with_index.map do |(from, to), i|
            late = dice.rand(-6..6) * 60
            Shift.new(place:, till:, seller: place.staff[(day + i + (2 * t)) % place.staff.size], from: from + late,
                      to: to && (to + late))
          end
        end
      end

      # Whoever sells at a till of this place then.
      def on_duty(shifts, moment, rng)
        (shifts.select { it.cover?(moment) }.sample(random: rng) || shifts.first).stand
      end

      # Whatever the time is when the visitor arrives, people have been at work for a while and still are.
      def today(script)
        now = Time.at(script.ends_at)
        first = [script.time(script.days, 5, 45), now - (4 * 3600)].min
        starts = Array.new(5) { first + (it * TODAY) }.select { it < now - 1800 }
        starts.zip(starts.drop(1).map { it + 900 }) # a quarter of an hour to hand over
      end
      private_class_method :today
    end
  end
end
