# frozen_string_literal: true

module Jwallet
  module Demo
    # What Ines puts aside: a trip two thirds paid for, a bike she reached the
    # goal for last week, and a rainy day fund that lives off her round-ups.
    # From here on her half of the rent and a little for the trip go by themselves, and two budgets keep count.
    class Pots
      INES = Catalog::INES
      # opens: days before the end. deposits: how often, how much and how many times. due: days after the end.
      PLANS = [
        { name: "Lisbon in May", goal: 2_400_00, due: 130, opens: 112, every: 14, amount: 200_00, times: 8 },
        { name: "New bike", goal: 650_00, due: 20, opens: 76, every: 10, amount: 92_90, times: 7 },
        { name: "Rainy day", opens: 90, every: 21, amount: 60_00, times: 4, round_ups: 2 }
      ].freeze
      # The boiler broke once.
      RAINY_DAY = { left: 33, amount: 85_00 }.freeze

      def initialize(builder, actions, script)
        @builder = builder
        @actions = actions
        @script = script
        @pots = {}
        @planned = Set.new
        @customer = Customer.new(actions, rng: Random.new(29))
      end

      def plan(day)
        return unless @actions.world.buyers.key?(INES.slug)

        left = @script.days - day
        PLANS.each { |pot| follow(pot, day, left) }
        rainy = @pots["Rainy day"] or return
        ines(day, 22) { @actions.move_round_ups(INES) }
        ines(day, 12) { @actions.save_up(INES, rainy, RAINY_DAY[:amount], out: true) } if left == RAINY_DAY[:left]
        ines(day, 21) { plan_ahead } if left == 1
      end

      private

      def ines(day, hour, &) = @builder.later(day, hour, INES.slug, &)

      def plan_ahead
        tomorrow = Time.at(@script.ends_at).utc.to_date + 1
        rent_day = Date.new(tomorrow.year, tomorrow.month, 1)
        rent_day = rent_day.next_month if rent_day < tomorrow
        friday = tomorrow + ((5 - tomorrow.wday) % 7)
        @actions.set_budget(INES, 900_00)
        @actions.set_budget(INES, 60_00, shop: "northside-books")
        @actions.plan_ahead(INES, 420_00, every: "MONTH", first_on: rent_day, to: Catalog::MAYA, note: "My half of the rent")
        @actions.plan_ahead(INES, 50_00, every: "WEEK", first_on: friday, pot_id: @pots.fetch("Lisbon in May"))
      end

      def follow(pot, day, left)
        since = pot[:opens] - left
        return if since.negative?

        # In a shorter history she joins after a pot was due to open, and opens it on her first day.
        ines(day, 8) { start(pot) } if @planned.add?(pot[:name])
        nth, off = since.divmod(pot[:every])
        ines(day, 9) { deposit(pot, day) } if off.zero? && nth < pot[:times]
      end

      def start(pot)
        target_on = pot[:due] && Time.at(@script.ends_at + (pot[:due] * 86_400)).utc.to_date.iso8601
        id = @actions.open_pot(INES, pot[:name], goal: pot[:goal], target_on:)
        @actions.round_up(INES, id, pot[:round_ups]) if pot[:round_ups]
        @pots[pot[:name]] = id
      end

      # In a world shorter than the pot is old, the first deposit opens it.
      # Money still on its way from a bank cannot be set aside, so then it waits a day.
      def deposit(pot, day)
        @customer.top_up(INES, at_least: pot[:amount]) if @actions.balance(INES) < pot[:amount]
        @actions.save_up(INES, @pots[pot[:name]] || start(pot), pot[:amount])
      rescue Identity::LimitExceeded
        ines(day + 1, 9) { deposit(pot, day + 1) } if day + 1 < @script.days
      end
    end
  end
end
