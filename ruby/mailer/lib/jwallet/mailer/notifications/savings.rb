# frozen_string_literal: true

module Jwallet
  module Mailer
    class Notifications
      # What a wallet does with money kept for later.
      module Savings
        HANDLERS = {
          "wallet.pot.goal_reached" => :pot_goal
        }.freeze

        private

        # Raising a goal starts a new one, so the amount is part of what is sent once.
        def pot_goal(payload, _at)
          pot = @db[Sequel[:wallet][:pots]].where(id: payload.fetch("pot_id"), status: "OPEN").first or return
          goal = payload.fetch("goal_minor")
          to_buyer(wallet_owner(pot[:wallet_id]), "pot_goal_reached", "pot_goal/#{pot[:id]}/#{goal}",
                   pot_id: pot[:id], pot: pot[:name], amount_minor: goal, currency: payload.fetch("currency"),
                   since: pot[:created_at].utc.iso8601)
        end
      end
    end
  end
end
