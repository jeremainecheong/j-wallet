# frozen_string_literal: true

module Jwallet
  module Mailer
    # Savings pots and planned payments.
    module Templates
      define("pot_goal_reached", "savings", needs: %w[amount_minor currency pot pot_id since]) do |d, links|
        Content.new(
          subject: "You reached your goal for #{d['pot']}", preview: "#{money(d)} is saved.",
          eyebrow: "Savings", title: "You did it", amount: money(d),
          blocks: [[:text, "#{d['pot']} is full. Move the money back to your balance when you need it, or keep going."],
                   [:rows, [["Pot", d["pot"]], ["Started", Format.date(d["since"])]]],
                   [:button, "See the pot", links.pot(d["pot_id"])]],
          reason: CHOOSE_REASON
        )
      end

      define("planned_payment_short", "account", needs: %w[amount_minor currency destination due_on free_minor]) do |d, links|
        day = Format.date(d["due_on"])
        free = Format.money(d["free_minor"], d["currency"])
        Content.new(
          subject: "Your payment to #{d['destination']} needs more money", preview: "It is planned for #{day}.",
          eyebrow: "Planned payment", title: "You are a little short", amount: money(d),
          blocks: [[:text, "This goes to #{d['destination']} on #{day}, and you have #{free} " \
                           "for it now. Top up before then, or change the payment."],
                   [:button, "Top up", links.wallet], [:link, "Change the payment", links.planned]],
          reason: BUYER_REASON
        )
      end

      define("planned_payment_missed", "account", needs: %w[amount_minor currency destination due_on why paused]) do |d, links|
        next_step = if d["paused"]
                      "That is three in a row, so we have paused it. Resume it when you are ready."
                    else
                      "We tried for a day. We will not send it late; if it is still due, send it yourself."
                    end
        Content.new(
          subject: "Your payment to #{d['destination']} did not go through", preview: "#{d['why']}.",
          eyebrow: "Planned payment", title: "Your payment was missed", amount: money(d),
          blocks: [[:text, "#{d['why'].delete_suffix('.')}. #{next_step}"],
                   [:rows, [["To", d["destination"]], ["Planned for", Format.date(d["due_on"])]]],
                   [:button, "See planned payments", links.planned]],
          reason: BUYER_REASON
        )
      end

      define("budget_reached", "savings", needs: %w[currency month level budget_minor spent_minor]) do |d, links|
        spent, budget = d.values_at("spent_minor", "budget_minor").map { Format.money(it, d["currency"]) }
        left = Format.money([d["budget_minor"] - d["spent_minor"], 0].max, d["currency"])
        what = d["shop"] || "everything"
        month = Date.iso8601(d["month"]).strftime("%B")
        subject, title, text =
          if d["level"] == 100
            ["You have used your #{month} budget for #{what}", "Budget used",
             "That is the whole #{budget} for #{month}. You can keep paying; a budget only keeps count."]
          else
            ["#{left} left of your #{month} budget for #{what}", "Nearly there",
             "You planned #{budget} for #{month}, so #{left} is left."]
          end
        Content.new(
          subject:, title:, preview: "#{spent} of #{budget} so far.", eyebrow: "Budget", amount: spent,
          blocks: [[:text, text],
                   [:button, "See your spending", links.spending]],
          reason: CHOOSE_REASON
        )
      end
    end
  end
end
