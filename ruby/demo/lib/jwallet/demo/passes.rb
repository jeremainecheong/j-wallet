# frozen_string_literal: true

module Jwallet
  module Demo
    # What shops sell that renews by itself, and the people who joined: most
    # stay, some leave or take a break, and two have a payment that did not go
    # through when the visitor arrives.
    class Passes
      INES = Catalog::INES
      # opens: a day of a 180-day story. wanted: how many join before it ends.
      # moves_to: the plan some of its members find they want instead.
      Plan = Data.define(:slug, :shop, :opens, :wanted, :terms, :moves_to) do
        def initialize(moves_to: nil, **) = super
      end
      PLANS = [
        Plan.new(slug: "daily-paper", shop: "fern-and-field", opens: 38, wanted: 22,
                 terms: { name: "Daily paper", description: "Any newspaper on the rack, every day we are open.",
                          amount: 3900, period_unit: "MONTH", trial_days: 7, switchable: true,
                          included: { includes: "newspaper", includes_count: 1, includes_every: "DAY" } }),
        Plan.new(slug: "local-paper", shop: "fern-and-field", opens: 60, wanted: 14, moves_to: "daily-paper",
                 terms: { name: "Local paper", description: "The Brooklyn morning paper, every day we are open.",
                          amount: 2400, period_unit: "MONTH", switchable: true,
                          included: { includes: "local paper", includes_count: 1, includes_every: "DAY" } }),
        Plan.new(slug: "flower-box", shop: "fern-and-field", opens: 70, wanted: 9,
                 terms: { name: "Flower box", description: "What is in season, waiting at the counter every two weeks.",
                          amount: 1650, period_unit: "WEEK", period_count: 2,
                          included: { includes: "box of flowers", includes_count: 1, includes_every: "PERIOD" } }),
        Plan.new(slug: "friends", shop: "fern-and-field", opens: 104, wanted: 6,
                 terms: { name: "Friends of Fern & Field", description: "10% off everything, and first pick of new things.",
                          amount: 6000, period_unit: "YEAR" }),
        Plan.new(slug: "book-club", shop: "northside-books", opens: 92, wanted: 9,
                 terms: { name: "Book club", description: "A new paperback each month, and a chair to argue about it in.",
                          amount: 2200, period_unit: "MONTH", trial_days: 14 }),
        Plan.new(slug: "plant-box", shop: "juniper-and-rust", opens: 88, wanted: 6,
                 terms: { name: "Plant box", description: "Something green and hard to kill, once a month.",
                          amount: 3400, period_unit: "MONTH" }),
        Plan.new(slug: "record-of-the-month", shop: "velvet-anchor", opens: 112, wanted: 7,
                 terms: { name: "Record of the month", description: "Picked by Dara, pressed on something heavy.",
                          amount: 3200, period_unit: "MONTH" })
      ].freeze
      # Hours at which what is due gets done. In the app that is every minute.
      ROUNDS = [6, 13, 20].freeze
      LANE = "subscriptions"
      # Members come in for their newspaper in the morning, or at lunch, on most
      # days. Pages look back a month, so only the last weeks are written.
      VISITS = [9, 12].freeze
      VISITED_DAYS = 32

      def initialize(builder, actions, script)
        @builder = builder
        @actions = actions
        @script = script
        @customer = Customer.new(actions, rng: Random.new(31))
        @plans = {}
        @joining = {}
        PLANS.each { |plan| @joining[plan.slug] = members_of(plan) }
        @joining = @joining.values.flatten(1).group_by(&:first)
        short_of_money.each { |day, *rest| (@joining[day] ||= []) << [day, *rest] }
      end

      def plan(day)
        PLANS.each do |plan|
          @builder.later(day, 8, plan.shop) { offer(plan) } if on_stage(plan.opens) == day
        end
        @joining.fetch(day, []).each do |_, plan, buyer, fate|
          @builder.later(day, 15, buyer.slug) { join(day, plan, buyer, fate) }
        end
        ines(day)
        VISITS.each { |hour| @builder.later(day, hour, LANE) { visit(day) } } if @script.days - day <= VISITED_DAYS
        ROUNDS.each { |hour| @builder.later(day, hour, LANE) { @actions.renew_subscriptions } }
      end

      private

      def on_stage(day) = day * @script.days / 180
      def offer(plan) = @plans[plan.slug] = @actions.offer_plan(Catalog.shop(plan.shop), **plan.terms)

      # Regulars first. Everyone's story is settled in advance, with dice of its own.
      def members_of(plan)
        rng = Random.new(plan.slug.sum)
        # Nobody has both of two passes of the same kind.
        taken = plan.moves_to ? @joining.fetch(plan.moves_to).map { it[2] } : []
        people = (Catalog.crowd - unlucky - taken).shuffle(random: rng).partition { it.favourites.include?(plan.shop) }.flatten
        people.first(plan.wanted).filter_map do |buyer|
          first = on_stage([plan.opens, buyer.joins].max) + 1
          next if first >= @script.days - 1

          [rng.rand(first...@script.days), plan, buyer, fate(rng, plan)]
        end
      end

      # What becomes of a member, and after how many days.
      def fate(rng, plan)
        case rng.rand
        when (0.28..0.75) then [:moves, rng.rand(9..30)] if plan.moves_to
        when ...0.2 then [:leaves, rng.rand(12..70)]
        when ...0.28 then [:rests, rng.rand(12..50)]
        end
      end

      # Two people whose payment falls due yesterday, a moment after they gave their money away.
      def unlucky = @unlucky ||= Catalog.crowd.select { it.verified? && it.joins < 100 }.last(2)

      def short_of_money
        days = [["daily-paper", 7], ["flower-box", 14]].map { |slug, free| [slug, @script.days - 1 - free] }
        days.zip(unlucky).filter_map do |(slug, day), buyer|
          plan = PLANS.find { it.slug == slug }
          [day, plan, buyer, [:runs_dry, @script.days - 1 - day]] if day > on_stage([plan.opens, buyer.joins].max)
        end
      end

      def join(day, plan, buyer, fate)
        plan_id = @plans[plan.slug] or return
        id = subscribe(plan, plan_id, buyer, dry: fate&.first == :runs_dry)
        return unless fate

        what, after = fate
        @builder.later(day + after, what == :runs_dry ? 14 : 18, buyer.slug) { play_out(what, id, buyer, plan) }
      end

      def play_out(what, id, buyer, plan)
        case what
        when :leaves then @actions.leave(id)
        when :rests then @actions.take_a_break(id, 1)
        when :moves then move(id, buyer, @plans[plan.moves_to])
        when :runs_dry
          left = @actions.balance(buyer) - 400
          @actions.send_money(buyer, Catalog::MAYA, left) if left.positive?
        end
      rescue Subscriptions::Refused
        nil # it ended before they got to it
      end

      # At once for whoever can pay the difference, otherwise from the next payment on.
      def move(id, buyer, plan_id)
        way = @actions.ways_to_switch(id).find { it[:plan][:id] == plan_id } or return
        due_today = way[:now]&.due_today
        at_once = due_today && (buyer.habit == "card" || @actions.balance(buyer) >= due_today)
        @actions.switch_plan(buyer, id, plan_id, **(at_once ? { at: "NOW", due_today: } : { at: "PERIOD_END" }))
      end

      def subscribe(plan, plan_id, buyer, dry: false)
        amount = plan.terms.fetch(:amount)
        by_card = !dry && (buyer.habit == "card" || buyer.tier == "UNVERIFIED")
        by_card = !@customer.top_up(buyer, at_least: amount) && !dry unless by_card || @actions.balance(buyer) >= amount
        @actions.subscribe(buyer, plan_id, by: by_card ? "CARD" : "WALLET", backed: !by_card && !dry && buyer.slug.sum.even?)
      end

      # Ines still has hers today: the visitor is the one to use it.
      def visit(day)
        rng = Random.new(day)
        @actions.ready_to_use(day == @script.days ? Catalog.crowd : [*Catalog.crowd, INES]).each do |id|
          @actions.use_pass(id, ago: rng.rand(1500)) if rng.rand < 0.45
        end
      end

      # The visitor's own: one she has kept for months, one on its free days, one she is taking a break from.
      def ines(day)
        left = @script.days - day
        case left
        when 97 then hers(day, "daily-paper", by: "WALLET", backed: true)
        when 50 then hers(day, "record-of-the-month", by: "WALLET") { |id| pause_later(id, day + 28) }
        when 6 then hers(day, "book-club", by: "CARD")
        end
      end

      def hers(day, slug, by:, backed: false)
        plan = PLANS.find { it.slug == slug }
        @builder.later(day, 12, INES.slug) do
          plan_id = @plans[slug] or next
          @customer.top_up(INES, at_least: plan.terms.fetch(:amount)) if @actions.balance(INES) < plan.terms.fetch(:amount)
          id = @actions.subscribe(INES, plan_id, by:, backed:)
          yield id if block_given?
        end
      end

      def pause_later(id, day) = @builder.later(day, 19, INES.slug) { @actions.take_a_break(id, 2) }
    end
  end
end
