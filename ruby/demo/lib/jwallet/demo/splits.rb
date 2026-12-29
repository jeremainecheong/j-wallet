# frozen_string_literal: true

module Jwallet
  module Demo
    # Ines and her friends settle up: a cabin weekend everyone has paid for, a
    # pottery class still waiting on one person, and two requests for her to
    # answer when the visitor arrives.
    class Splits
      LANE = Catalog::INES.slug
      THEO, PRIYA, CALLUM = Catalog.buyers.values_at(2, 3, 4)
      # What Ines asks for. answers: who pays, and how many days later. Anyone left out has not paid yet.
      ASKS = [
        { days_left: 9, hour: 19, note: "Cabin weekend", own_share: 120_00,
          answers: { Catalog::MAYA => 1, CALLUM => 1, PRIYA => 2 },
          shares: { Catalog::MAYA => 120_00, CALLUM => 120_00, PRIYA => 120_00 } },
        { days_left: 3, hour: 12, note: "Wheel throwing class", own_share: 75_00, answers: { Catalog::MAYA => 1, THEO => 2 },
          shares: { Catalog::MAYA => 75_00, THEO => 75_00, PRIYA => 75_00 }, shop: "plum-harbor" },
        { days_left: 2, hour: 18, note: "Concert ticket", shares: { CALLUM => 45_00 }, answers: {} }
      ].freeze
      # What Ines is asked for: she paid Maya before, and has yet to answer the last two.
      ASKED = [
        { days_left: 12, hour: 17, from: Catalog::MAYA, amount: 22_40, note: "Train tickets", paid_after: 1 },
        { days_left: 1, hour: 11, from: THEO, amount: 14_20, note: "Airport taxi" },
        { days_left: 1, hour: 18, from: Catalog::MAYA, amount: 18_75, note: "Flowers for Hana" }
      ].freeze

      def initialize(builder, actions, script)
        @builder = builder
        @actions = actions
        @script = script
        @customer = Customer.new(actions, rng: Random.new(17))
      end

      def plan(day)
        ASKS.each { |plan| ask(plan, day) if day == @script.days - plan[:days_left] }
        ASKED.each { |plan| ask_ines(plan, day) if day == @script.days - plan[:days_left] }
      end

      private

      # Everything here is Ines's, so it happens in her lane, one thing after another.
      def ask(plan, day)
        @builder.later(day, plan[:hour], LANE) do
          order_id = plan[:shop] && class_for_everyone(plan)
          requests = @actions.ask(Catalog::INES, plan[:shares], order_id:, **plan.slice(:note, :own_share))
          plan[:answers].each do |friend, wait|
            pay_later(day + wait, friend, requests.fetch(friend), plan[:shares].fetch(friend))
          end
        end
      end

      def class_for_everyone(plan)
        shop = Catalog.shop(plan[:shop])
        amount = plan[:own_share] + plan[:shares].values.sum
        order_id = @actions.order(shop, plan[:note], amount)
        @actions.pay(shop, Catalog::INES, plan[:note], order_id, amount, from_wallet: 0)
        Timeline.pass(300)
        order_id
      end

      def ask_ines(plan, day)
        @builder.later(day, plan[:hour], LANE) do
          request_id = @actions.ask(plan[:from], { Catalog::INES => plan[:amount] }, note: plan[:note]).values.first
          pay_later(day + plan[:paid_after], Catalog::INES, request_id, plan[:amount]) if plan[:paid_after]
        end
      end

      def pay_later(day, buyer, request_id, amount)
        @builder.later(day, 9, LANE) { pay(buyer, request_id, amount) }
      end

      # The friend may be out shopping with the same money at the same moment.
      def pay(buyer, request_id, amount, tries: 3)
        @customer.top_up(buyer, at_least: amount) if @actions.balance(buyer) < amount
        @actions.pay_request(buyer, request_id)
      rescue Ledger::InsufficientFunds
        (tries -= 1).positive? ? retry : raise
      end
    end
  end
end
