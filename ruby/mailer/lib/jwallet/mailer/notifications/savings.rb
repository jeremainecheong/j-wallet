# frozen_string_literal: true

module Jwallet
  module Mailer
    class Notifications
      # What savings pots and planned payments tell their owner.
      module Savings
        HANDLERS = {
          "wallet.pot.goal_reached" => :pot_goal,
          "wallet.schedule.short" => :schedule_short,
          "wallet.schedule.missed" => :schedule_missed,
          "wallet.budget.reached" => :budget_reached
        }.freeze

        PLANNED = <<~SQL
          SELECT s.id, s.wallet_id, p.name AS pot, a.email
            FROM wallet.schedules s
            LEFT JOIN wallet.pots p ON p.id = s.pot_id
            LEFT JOIN wallet.wallets w ON w.id = s.to_wallet_id
            LEFT JOIN identity.buyer_accounts a ON a.buyer_id = w.owner_id
           WHERE s.id = ?
        SQL

        BUDGET = <<~SQL
          SELECT b.wallet_id, m.name AS shop FROM wallet.budgets b LEFT JOIN onboarding.merchants m ON m.id = b.merchant_id
           WHERE b.id = ?
        SQL

        private

        # Raising a goal starts a new one, so the amount is part of what is sent once.
        def pot_goal(payload, _at)
          pot = @db[Sequel[:wallet][:pots]].where(id: payload.fetch("pot_id"), status: "OPEN").first or return
          goal = payload.fetch("goal_minor")
          to_buyer(wallet_owner(pot[:wallet_id]), "pot_goal_reached", "pot_goal/#{pot[:id]}/#{goal}",
                   pot_id: pot[:id], pot: pot[:name], amount_minor: goal, currency: payload.fetch("currency"),
                   since: pot[:created_at].utc.iso8601)
        end

        # Once for each budget, month and line crossed. Nothing when it was removed since.
        def budget_reached(payload, _at)
          budget = @db.fetch(BUDGET, payload.fetch("budget_id")).first or return
          to_buyer(wallet_owner(budget[:wallet_id]), "budget_reached",
                   "budget/#{payload.values_at('budget_id', 'month', 'level').join('/')}",
                   shop: budget[:shop], month: "#{payload.fetch('month')}-01", level: payload.fetch("level"),
                   budget_minor: payload.fetch("budget_minor"), spent_minor: payload.fetch("spent_minor"),
                   currency: payload.fetch("currency"))
        end

        def schedule_short(payload, _at)
          planned(payload, "planned_payment_short", free_minor: payload.fetch("free_minor"))
        end

        def schedule_missed(payload, _at)
          planned(payload, "planned_payment_missed", why: payload.fetch("why"), paused: payload.fetch("paused"))
        end

        # One email for each date, saying who or which pot the money was for.
        def planned(payload, template, **)
          schedule = @db.fetch(PLANNED, payload.fetch("schedule_id")).first or return
          to_buyer(wallet_owner(schedule[:wallet_id]), template, "#{template}/#{schedule[:id]}/#{payload.fetch('due_on')}",
                   destination: schedule[:pot] || schedule[:email] || "A sandbox guest", due_on: payload.fetch("due_on"),
                   **, **amount(payload))
        end
      end
    end
  end
end
