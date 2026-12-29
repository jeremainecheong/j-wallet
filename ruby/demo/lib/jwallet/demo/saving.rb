# frozen_string_literal: true

module Jwallet
  module Demo
    # The part of Actions that deals with savings pots, planned payments and budgets.
    module Saving
      # Returns the pot's id.
      def open_pot(buyer, name, goal: nil, target_on: nil)
        Savings.create(db, actor: Actions::ACTOR, key: key, wallet_id: wallet_of(buyer), name:, goal:, target_on:)
      end

      def save_up(buyer, pot_id, amount, out: false)
        Savings.move(db, actor: Actions::ACTOR, key: key, wallet_id: wallet_of(buyer), pot_id:, amount: usd(amount), out:)
      end

      def round_up(buyer, pot_id, multiple)
        Savings::RoundUps.set(db, wallet_id: wallet_of(buyer), pot_id:, multiple:)
      end

      def move_round_ups(buyer) = Savings::RoundUps.move_now(db, actor: Actions::ACTOR, key: key, wallet_id: wallet_of(buyer))

      # On everything, or at one shop.
      def set_budget(buyer, amount_minor, shop: nil)
        merchant_id = shop && world.shop(shop).fetch("merchant_id")
        Spending.set_budget(db, wallet_id: wallet_of(buyer), amount_minor:, time_zone: "UTC", merchant_id:)
      end

      # To another buyer, or into one of the buyer's own pots.
      def plan_ahead(buyer, amount, every:, first_on:, to: nil, pot_id: nil, note: "")
        ::Schedules.create(db, actor: Actions::ACTOR, key: key, wallet_id: wallet_of(buyer), amount: usd(amount), every:, note:,
                               first_on: first_on.iso8601, time_zone: "UTC", to_wallet_id: to && wallet_of(to), pot_id:)
      end
    end
  end
end
