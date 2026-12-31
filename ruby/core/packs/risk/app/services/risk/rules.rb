# frozen_string_literal: true

module Risk
  # What makes something look like fraud, and how much. Points add up; the
  # texts are for staff. Changing one means running bin/risk-replay, which
  # counts how many honest customers it would have stopped.
  module Rules
    # Rules of one family do not add up: only the strongest counts, so one
    # fact is never counted twice.
    Rule = Data.define(:id, :family, :operations, :points, :fires, :text) do
      def explain(signals) = format(text, signals.to_h { |name, value| [name.to_sym, Rules.show(name, value)] })
    end

    CARDS = %w[card_payment top_up].freeze
    PEOPLE = %w[card_payment wallet_payment top_up transfer].freeze
    @all = []

    class << self
      attr_reader :all

      # [Rule, text] of the rules that fire, strongest first, one per family.
      def firing(operation, signals)
        fired = all.select { |rule| rule.operations.include?(operation) && rule.fires.call(signals) }
        fired.sort_by { |rule| -rule.points }.uniq(&:family).map { |rule| [rule, rule.explain(signals)] }
      end

      def show(name, value)
        return value unless value && Signals::NAMES.dig(name, 1) == "money"

        "$#{(value / 100).to_s.gsub(/(\d)(?=(\d{3})+$)/, '\1,')}"
      end

      private

      def rule(id, points, on, text, family: id, &fires)
        @all << Rule.new(id:, family:, operations: on, points:, fires:, text:)
      end

      # A fact that is not known is nil, and nil meets no rule.
      def at_least?(value, floor) = !value.nil? && value >= floor
      def under?(value, ceiling) = !value.nil? && value < ceiling
    end

    # ---- Trying out stolen cards ---------------------------------------
    rule("many_cards", 95, CARDS, "%<cards_tried>s different cards tried in 10 minutes", family: "cards") do |s|
      at_least?(s["cards_tried"], 5)
    end
    rule("several_cards", 40, CARDS, "%<cards_tried>s different cards tried in 10 minutes", family: "cards") do |s|
      at_least?(s["cards_tried"], 3)
    end
    rule("many_declines", 95, CARDS, "%<declines>s cards declined in an hour", family: "declines") do |s|
      at_least?(s["declines"], 8)
    end
    rule("several_declines", 45, CARDS, "%<declines>s cards declined in an hour", family: "declines") do |s|
      at_least?(s["declines"], 4)
    end
    rule("shop_card_testing", 95, %w[card_payment],
         "The shop is being used to try out cards: %<shop_tries_10m>s in 10 minutes, %<shop_declined_share>s%% declined") do |s|
      s["guest"] && at_least?(s["shop_tries_10m"], 12) && at_least?(s["shop_declined_share"], 60)
    end

    # ---- Somebody else in the account ----------------------------------
    rule("new_device_new_person_large", 60, %w[transfer],
         "%<amount>s to somebody new from a browser first used today", family: "device") do |s|
      s["new_device"] && s["new_recipient"] && at_least?(s["amount"], 200_00)
    end
    rule("new_device_new_person", 45, %w[transfer],
         "Sending to somebody new from a browser first used today", family: "device") do |s|
      s["new_device"] && s["new_recipient"]
    end
    rule("new_device_large", 40, PAYMENTS, "%<amount>s from a browser first used today", family: "device") do |s|
      s["new_device"] && at_least?(s["amount"], 300_00)
    end
    rule("new_device", 15, PEOPLE, "From a browser first used today", family: "device") do |s|
      s["new_device"]
    end
    rule("shared_device", 40, PEOPLE, "%<people_on_device>s customers used this browser today") do |s|
      at_least?(s["people_on_device"], 4)
    end
    rule("far_more_than_usual", 35, PEOPLE, "%<times_usual>s times the most they have done before", family: "usual") do |s|
      at_least?(s["times_usual"], 5) && at_least?(s["amount"], 200_00)
    end
    rule("more_than_usual", 20, PEOPLE, "%<times_usual>s times the most they have done before", family: "usual") do |s|
      at_least?(s["times_usual"], 2) && at_least?(s["amount"], 100_00)
    end
    rule("racing", 60, PEOPLE, "%<tries_10m>s payments, transfers and top-ups in 10 minutes") do |s|
      at_least?(s["tries_10m"], 15)
    end
    rule("stopped_already", 20, PEOPLE, "Already stopped %<stopped_today>s times today") do |s|
      at_least?(s["stopped_today"], 2)
    end

    # ---- Moving stolen money on ----------------------------------------
    # From $100: new customers top up and pay a friend back for dinner.
    rule("card_money_straight_out", 45, %w[transfer],
         "Sending on money added by card today (%<card_money_today>s), new account") do |s|
      under?(s["account_age_days"], 14) && at_least?(s["amount"], 100_00) && s["card_money_today"] * 2 >= s["amount"]
    end
    rule("collecting_account", 45, %w[transfer],
         "%<recipient_senders>s people paid this %<recipient_age_days>s day old account today") do |s|
      at_least?(s["recipient_senders"], 6) && under?(s["recipient_age_days"], 30)
    end
    rule("to_new_account", 20, %w[transfer], "A first transfer to an account opened %<recipient_age_days>s days ago") do |s|
      s["new_recipient"] && under?(s["recipient_age_days"], 7) && at_least?(s["amount"], 100_00)
    end
    rule("large_to_new_person", 20, %w[transfer], "A first transfer to this person, %<amount>s") do |s|
      s["new_recipient"] && at_least?(s["amount"], 500_00)
    end

    # ---- New faces with large amounts ----------------------------------
    rule("new_account_large", 30, PEOPLE, "Joined %<account_age_days>s days ago, %<amount>s") do |s|
      under?(s["account_age_days"], 3) && at_least?(s["amount"], 300_00)
    end
    rule("large_guest", 60, %w[card_payment], "%<amount>s by card without an account") do |s|
      s["guest"] && at_least?(s["amount"], 1_500_00)
    end
    # Once happens to honest people whose card was stolen elsewhere; they go
    # on shopping. Twice is a habit.
    rule("disputed_often", 60, CARDS, "Said %<disputed_before>s earlier payments were not theirs", family: "disputed") do |s|
      at_least?(s["disputed_before"], 2)
    end
    rule("disputed_once", 30, CARDS, "Said an earlier payment was not theirs", family: "disputed") do |s|
      at_least?(s["disputed_before"], 1)
    end

    # ---- What only shows across everybody's payments (Findings) ---------
    # A guest may still sign in and pay.
    rule("testing_wave", 90, %w[card_payment], "Stolen cards are being tried at many shops at once, and this is a guest") do |s|
      s["testing_wave"]
    end
    rule("passed_along", 60, %w[transfer],
         "The sender or the recipient passed on money within an hour of getting it, in a chain of people", family: "live") do |s|
      s["passed_along"]
    end
    rule("takeover_spree", 60, %w[transfer], "Several accounts sent the sender or the recipient money from new browsers",
         family: "live") do |s|
      s["takeover_spree"]
    end
    rule("card_money_moved", 60, %w[transfer],
         "New accounts moved money added by card through the sender or the recipient, in small pieces", family: "live") do |s|
      s["card_money_moved"]
    end
    rule("takeover_network", 60, %w[transfer], "One of several accounts sending to somebody new from new browsers on one network",
         family: "device") do |s|
      s["takeover_network"] && s["new_device"] && s["new_recipient"]
    end

    # ---- Shops that are not what they seem -----------------------------
    rule("new_shop_large_payout", 35, %w[payout], "The shop joined %<shop_age_days>s days ago, %<amount>s") do |s|
      under?(s["shop_age_days"], 14) && at_least?(s["amount"], 1_500_00)
    end
    rule("payout_far_above_usual", 30, %w[payout], "%<times_usual>s times its largest payout") do |s|
      at_least?(s["times_usual"], 4) && at_least?(s["amount"], 1_000_00)
    end
    rule("shop_disputes", 45, %w[payout], "%<shop_disputes>s of %<shop_sales>s sales disputed") do |s|
      at_least?(s["shop_disputes"], 3) && s["shop_disputes"] * 50 >= s["shop_sales"]
    end
    rule("one_customer", 35, %w[payout], "One customer made %<shop_top_customer_share>s%% of sales") do |s|
      at_least?(s["shop_top_customer_share"], 60) && at_least?(s["shop_sales"], 3) && at_least?(s["amount"], 300_00)
    end
    rule("doubtful_sales", 45, %w[payout], "%<shop_doubtful_share>s%% of sales looked wrong") do |s|
      at_least?(s["shop_doubtful_share"], 25) && at_least?(s["amount"], 100_00)
    end
    @all.freeze
  end
end
