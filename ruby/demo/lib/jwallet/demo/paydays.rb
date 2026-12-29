# frozen_string_literal: true

module Jwallet
  module Demo
    # How each shop gets its money: when its regular payouts run, where they
    # go, and the times somebody could not wait and asked for one.
    class Paydays
      SETTLE_DAYS = 2
      LANE = "payouts" # one at a time: each payout reads the shop's whole balance history
      BANKS = ["Larkfield Bank", "Tidewater Credit Union", "Granite Mutual"].freeze
      NO_INSTANT = %w[quillfeather].freeze # its bank does not take instant payouts

      # Everyone else is paid weekly, on a day that falls in the middle of the
      # visit's week, so there is something in the balance to pay out.
      SCHEDULES = {
        "marrow-street-bakery" => { frequency: "DAILY" },
        "quillfeather" => { frequency: "MONTHLY", day_of_month: 31 },
        "plum-harbor" => { frequency: "MONTHLY", day_of_month: 1 },
        "velvet-anchor" => { frequency: "MANUAL" }
      }.freeze

      # days before the end, share of the balance, how fast, and whether the bank turned it down.
      Ask = Data.define(:days_left, :share, :speed, :refused) do
        def initialize(refused: false, **) = super
      end
      ASKS = {
        "fern-and-field" => [Ask.new(days_left: 64, share: 1.0, speed: "INSTANT"),
                             Ask.new(days_left: 36, share: 0.5, speed: "INSTANT"),
                             Ask.new(days_left: 16, share: 0.7, speed: "INSTANT", refused: true),
                             Ask.new(days_left: 8, share: 0.6, speed: "INSTANT"),
                             Ask.new(days_left: 1, share: 0.4, speed: "STANDARD")],
        "velvet-anchor" => [72, 58, 45, 31, 17, 4].map { |left| Ask.new(days_left: left, share: 1.0, speed: "STANDARD") } +
                           [Ask.new(days_left: 24, share: 0.5, speed: "INSTANT")]
      }.freeze

      def initialize(builder, actions, script)
        @builder = builder
        @actions = actions
        @script = script
      end

      # Before Stripe's first word about the account, so that it never looks like a change of bank.
      def self.bank(shop)
        { bank_name: BANKS[shop.slug.sum % BANKS.size], last4: format("%04d", (shop.slug.sum * 37) % 10_000),
          instant: !NO_INSTANT.include?(shop.slug) }
      end

      def open(shop)
        Payouts.set_schedule(@actions.db, merchant_id: merchant(shop), **schedule(shop))
      end

      # Who is paid this morning.
      def due?(shop, day) = Payouts::Schedule.new(weekday: nil, day_of_month: nil, **schedule(shop)).on?(date(day))

      def pay(shop, day)
        payout = @actions.pay_out(shop) or return
        if shop.trait?("payout_fails") && !@bounced && day > @script.days * 0.85
          @bounced = true
          return @builder.later(day + 1, 10, LANE) { @actions.bounce(payout, "account_closed") }
        end
        lands(payout, day)
      end

      # What people ask for during the day, as [hour, shop, ask].
      def asks(day)
        ASKS.flat_map do |slug, asks|
          next [] unless @actions.world.shops.key?(slug)

          asks.select { |ask| @script.days - ask.days_left == day }.map { |ask| [Catalog.shop(slug), ask] }
        end
      end

      def ask(shop, ask, day)
        payout = @actions.ask_for_payout(shop, share: ask.share, method: ask.speed, refused: ask.refused) or return
        return lands(payout, day) if payout["method"] == "STANDARD"

        Timeline.pass(rand(2..11) * 60)
        @actions.land(payout)
      end

      private

      def lands(payout, day) = @builder.later(day + SETTLE_DAYS, 9, LANE) { @actions.land(payout) }
      def merchant(shop) = @actions.world.shop(shop).fetch("merchant_id")
      def date(day) = @script.time(day, 12).utc.to_date

      def schedule(shop)
        SCHEDULES.fetch(shop.slug) do
          { frequency: "WEEKLY", weekday: (date(@script.days) + 3 + (shop.slug.sum % 2)).cwday }
        end
      end
    end
  end
end
