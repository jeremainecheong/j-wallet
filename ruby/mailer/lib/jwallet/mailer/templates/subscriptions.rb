# frozen_string_literal: true

module Jwallet
  module Mailer
    # Emails to someone who subscribed to something a shop sells. Nobody can
    # turn these off: they are how a person knows what will be charged, when,
    # and how to stop it, so each one leads to the page where they can.
    module Templates
      # Turns the plan's data into words, shared by the templates below.
      class Subscribed
        UNITS = { "WEEK" => "week", "MONTH" => "month", "YEAR" => "year" }.freeze
        # What the buyer can do about a refusal. Never the bank's own code.
        REFUSALS = Hash.new("Your card was declined.").merge(
          "insufficient_funds" => "There was not enough money.",
          "expired_card" => "Your card has expired.",
          "card_removed" => "The card you chose is no longer in your wallet.",
          "wallet_unavailable" => "Your wallet could not be used.",
          "authentication_required" => "Your bank wants you to confirm this payment yourself."
        ).freeze

        attr_reader :plan, :shop

        def initialize(data, links)
          @data = data
          @links = links
          @plan = data.fetch("plan")
          @shop = data.fetch("merchant")
        end

        def page = @links.subscription(@data.fetch("subscription_id"))
        def price = Format.money(@data.fetch("amount_minor"), @data.fetch("currency"))
        def date(key) = Format.date(@data[key])
        def reason = "You are getting this because you subscribed to #{plan} from #{shop}."

        def rate
          unit = UNITS.fetch(@data.fetch("period_unit"))
          count = @data.fetch("period_count")
          count == 1 ? "#{price} a #{unit}" : "#{price} every #{count} #{unit}s"
        end

        def rows(*more) = [:rows, [["Plan", plan], ["Shop", shop], ["Price", rate], *more]]
        def button(words) = [:button, words, page]
      end

      SUBSCRIPTION_FACTS = %w[subscription_id merchant plan amount_minor currency period_unit period_count].freeze

      def self.subscription_email(name, needs: [], &build)
        define("subscription_#{name}", "account", needs: SUBSCRIPTION_FACTS + needs) do |d, links|
          about = Subscribed.new(d, links)
          Content.new(eyebrow: "Subscription", reason: about.reason, **yield(d, about))
        end
      end
      private_class_method :subscription_email

      subscription_email("started") do |d, s|
        trial = d["trial_until"]
        first = s.date(trial ? "trial_until" : "next_at")
        words = trial ? "It is free until #{first}. Then it is #{s.rate}." : "It is #{s.rate}, next on #{first}."
        { subject: "You joined #{s.plan} at #{s.shop}", preview: words, title: "You are in",
          blocks: [[:text, words], s.rows([trial ? "First payment" : "Next payment", first]), s.button("See your subscription"),
                   [:note, "It renews by itself until you cancel. You can cancel or pause it there at any time, in one step."]] }
      end

      REMINDERS = { "TRIALING" => "Your free trial ends soon", "PAUSED" => "Your break ends soon",
                    "ACTIVE" => "Your plan renews soon" }.freeze

      subscription_email("reminder", needs: %w[at after]) do |d, s|
        day = s.date("at")
        title = REMINDERS.fetch(d["after"])
        { subject: "#{s.plan}: #{s.price} on #{day}", preview: "Nothing to do if you want to keep it.", title:, amount: s.price,
          blocks: [[:text, "We will take this on #{day}. If you want to keep #{s.plan}, there is nothing to do. " \
                           "If not, cancel before then and you pay nothing."],
                   s.rows(["Payment", day]), s.button("Keep, pause or cancel")] }
      end

      subscription_email("balance_low", needs: %w[at balance_minor]) do |d, s|
        day = s.date("at")
        balance = Format.money(d["balance_minor"], d["currency"])
        { subject: "Add money for #{s.plan} by #{day}", preview: "Your balance is #{balance}.",
          title: "Your balance is a little low", amount: s.price,
          blocks: [[:text, "#{s.plan} renews on #{day}, and your balance is #{balance}. " \
                           "Add money before then, or choose a card to pay with instead."],
                   s.rows(["Payment", day]), s.button("Sort it out")] }
      end

      subscription_email("payment_failed", needs: %w[failure_code ends_at]) do |d, s|
        again = d["next_try_at"] && s.date("next_try_at")
        ends = s.date("ends_at")
        plan_b = again ? "We will try again on #{again}." : "Trying again will not help, so please pay another way."
        { subject: "Your payment for #{s.plan} did not go through", preview: "You still have it until #{ends}.",
          title: "That payment did not go through", amount: s.price,
          blocks: [[:text, "#{Subscribed::REFUSALS[d['failure_code']]} #{plan_b}"],
                   [:text, "You keep #{s.plan} for now. If it is still unpaid on #{ends}, it ends and you owe nothing."],
                   s.rows, s.button("Pay now")] }
      end

      subscription_email("pausing", needs: %w[pauses_at by]) do |d, s|
        back = d["resumes_at"] && s.date("resumes_at")
        who = d["by"] == "SHOP" ? "#{s.shop} is pausing it" : "It pauses"
        { subject: "#{s.plan} is taking a break", preview: "You pay nothing while it is paused.", title: "Enjoy the break",
          blocks: [[:text, "#{who} on #{s.date('pauses_at')}, when what you paid for runs out. " \
                           "You pay nothing while it is paused."],
                   s.rows(["Pauses", s.date("pauses_at")], ["Goes on", back || "When it is resumed"]),
                   s.button("See your subscription")] }
      end

      subscription_email("ending", needs: %w[ends_at by]) do |d, s|
        ends = s.date("ends_at")
        shop = d["by"] == "SHOP"
        words = shop ? "#{s.shop} is ending it." : "You cancelled it."
        { subject: "#{s.plan} ends on #{ends}", preview: "You will not be charged again.",
          title: shop ? "#{s.plan} is ending" : "You have cancelled",
          blocks: [[:text, "#{words} It is still yours until #{ends}, and you will not be charged again."],
                   s.rows(["Ends", ends]), s.button(shop ? "See your subscription" : "Changed your mind?")] }
      end

      subscription_email("switched", needs: %w[from next_at]) do |d, s|
        first = s.date("next_at")
        paid = d["paid_minor"] && Format.money(d["paid_minor"], d["currency"])
        off = Format.money(d["credit_minor"], d["currency"]) if d["credit_minor"].to_i.positive?
        saved = "We took #{off} off for what you had not used of #{d['from']}." if off
        words = "It is free until #{first}. Then it is #{s.rate}."
        words = "You paid #{paid} today. It is #{s.rate}, next on #{first}." if paid
        { subject: "You moved to #{s.plan} at #{s.shop}", preview: words, title: "You have switched", amount: paid,
          blocks: [[:text, words], *([[:text, saved]] if saved), s.rows([paid ? "Next payment" : "First payment", first]),
                   s.button("See your subscription")] }
      end

      subscription_email("switching", needs: %w[from at]) do |d, s|
        day = s.date("at")
        { subject: "You move to #{s.plan} on #{day}", preview: "Nothing to pay today.", title: "Your switch is set",
          blocks: [[:text, "You keep #{d['from']} until #{day}, which is paid for. Then #{s.plan} begins, at #{s.rate}. " \
                           "You can change your mind until then."],
                   s.rows(["Begins", day]), s.button("See your subscription")] }
      end

      ENDED_BECAUSE = {
        "payment_failed" => "We could not collect the last payment, so it has ended. You owe nothing.",
        "disputed" => "You asked your bank to take back a payment for it, so it has ended.",
        "shop_unavailable" => "The shop can no longer take payments, so it has ended. You owe nothing."
      }.freeze

      subscription_email("ended", needs: %w[reason]) do |d, s|
        { subject: "#{s.plan} has ended", preview: "You will not be charged again.", title: "It has ended",
          blocks: [[:text, ENDED_BECAUSE.fetch(d["reason"], "It has ended, and you will not be charged again.")],
                   s.rows, s.button("See your payments")] }
      end
    end
  end
end
