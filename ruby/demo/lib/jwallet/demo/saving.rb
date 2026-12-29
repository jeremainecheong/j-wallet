# frozen_string_literal: true

module Jwallet
  module Demo
    # The part of Actions that deals with savings pots.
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
    end
  end
end
