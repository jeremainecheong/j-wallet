# frozen_string_literal: true

module Jwallet
  module Demo
    # Plays the script day by day through real ledger flows. Mornings are for
    # money that moves by itself (settlement, releases, payouts); then people
    # get on with their day, several at a time, each in their own order.
    class Builder
      LANES = 8
      SETTLE_DAYS = 2
      REFUND_REASONS = ["Arrived damaged", "Changed their mind", "Wrong size", "Item out of stock", "Ordered twice"].freeze
      DISPUTE_REASONS = %w[product_not_received fraudulent product_unacceptable duplicate].freeze
      MAX_MISHAPS = 40
      # Disputes still open when the visitor arrives: days before the end, shop, how far along, reason.
      OPEN_CASES = [[6, "fern-and-field", "in_review", "product_not_received"],
                    [4, "fern-and-field", "drafted", "product_unacceptable"],
                    [3, "northside-books", "untouched", "fraudulent"], [1, "saltgrass", "untouched", "duplicate"]].freeze

      attr_reader :sales, :mishaps

      def initialize(actions:, script:, log: ->(message) { warn message }, progress: ->(*) {})
        @actions = actions
        @db = actions.db
        @script = script
        @log = log
        @progress = progress
        @rng = Random.new(41)
        @settlement = Settlement.new(actions)
        @agenda = Hash.new { |hash, day| hash[day] = [] }
        @day_started = {}
        @sales = Hash.new { |hash, slug| hash[slug] = [] }
        @lock = Mutex.new
        @splits = Splits.new(self, actions, script)
        @support_desk = SupportDesk.new(self, actions, script)
        @paydays = Paydays.new(self, actions, script)
        @pots = Pots.new(self, actions, script)
        @passes = Passes.new(self, actions, script)
        @counters = CounterDays.new(actions, script)
        @mishaps = 0
        @takeaway = Takeaway.new(actions)
        @bank_money = BankMoney.new(self, actions, script)
        @gifting = Gifting.new(self, actions, script)
        @bills = Bills::Clerk.new(self, actions, script)
      end

      def play
        (0..@script.days).each do |day|
          @day_started[day] = @db.get(Sequel.lit("now()"))
          newcomers(day)
          morning(day)
          open_cases(day)
          @support_desk.plan(day)
          @bank_money.plan(day)
          @splits.plan(day)
          @pots.plan(day)
          @passes.plan(day)
          @bills.plan(day)
          @gifting.plan(day)
          ask_for_payouts(day)
          run(events(day) + @counters.shifts(day) + @agenda.delete(day).to_a)
          run(@counters.closings(day))
          @progress.call(day, @script.days)
        end
        Finale.new(@actions, @script.ends_at).play
        fill_shelves
      end

      def fill_shelves
        @actions.counter.restock if @script.till_open?
        @takeaway.settle if @script.store_open?
      end

      # Something to do on a later day, unless the story ends first.
      def later(day, hour, lane, &work)
        at = @script.time(day, hour, @rng.rand(60))
        @lock.synchronize { @agenda[day] << [at, lane, work] } if @script.past?(at)
      end

      # The same for an exact time.
      def on(time, lane, &work)
        @lock.synchronize { @agenda[@script.day(time)] << [time, lane, work] } if @script.past?(time)
      end

      private

      def events(day) = @script.events(day).map { |event| [event.at, lane(event), -> { act(event, day) }] }

      def newcomers(day)
        front = ShopFront.new(@actions)
        run(@script.shops_opening(day).map { |s| [@script.time(day, 7, @rng.rand(50)), s.slug, -> { welcome(front, s, day) }] })
        run(@script.links_opening(day).map { |l| [@script.time(day, 7, 55), l.shop, -> { @actions.open_link(l) }] })
        run(@counters.openings(day))
        run([[@script.time(day, 7, 59), "store", -> { @takeaway.open(@script.utc_offset) }]]) if @script.store_opens?(day)
        run(@script.buyers_joining(day).map { |b| [@script.time(day, 8, @rng.rand(59)), b.slug, -> { @actions.join(b) }] })
      end

      def welcome(front, shop, day)
        front.open(shop)
        merchant_id = @actions.world.shop(shop).fetch("merchant_id")
        @paydays.open(shop)
        if shop.trait?("reserve")
          Funds.set_reserve_policy(@db, actor: Actions::ACTOR, key: SecureRandom.uuid, merchant_id:,
                                        reserve_bps: 1000, reserve_days: 30)
        end
        listen_for_events(shop, merchant_id) if shop.trait?("webhooks")
        later(@script.days - 1, 8, shop.slug) { front.look_in(shop) }
        subscribe(front, shop, day) if shop.trait?("subscribes")
        reward_regulars(front, shop, day)
        hand_out_codes(front, shop, day)
        sell_deals(front, shop, day)
        @gifting.open(front, shop, day)
        return unless shop.trait?("risk_hold")

        later(@script.days - 9, 11, shop.slug) do
          Funds.place_hold(@db, actor: Actions::ACTOR, key: SecureRandom.uuid, merchant_id:, amount: @actions.usd(300_00),
                                reason: "Reviewing an unusual run of large orders")
        end
      end

      def reward_regulars(front, shop, day)
        starts, terms = Catalog::REWARDS[shop.slug]
        later([starts * @script.days / 180, day + 1].max, 7, shop.slug) { front.give_rewards(shop, terms) } if terms
      end

      def hand_out_codes(front, shop, day)
        scaled = ->(wanted) { [wanted * @script.days / 180, day + 1].max }
        Catalog::CODES.fetch(shop.slug, []).each do |starts, terms, stops|
          later(scaled.call(starts), 7, shop.slug) { front.start_code(shop, terms) }
          later(scaled.call(stops) + 1, 7, shop.slug) { front.stop_code(shop, terms.fetch(:code)) } if stops
        end
      end

      def sell_deals(front, shop, day)
        starts, deals = Prepaying::DEALS[shop.slug]
        later([starts * @script.days / 180, day + 1].max, 7, shop.slug) { deals.each { front.sell_deal(shop, *it) } } if deals
      end

      # Outgrows the free plan within the week. Stripe collects each month from then on.
      def subscribe(front, shop, day)
        plan = Subscription.new(@actions, shop)
        first = day + 5
        later(first, 14, shop.slug) { plan.start("growth") }
        (first + 32).step(@script.days, 31) { |renewed| later(renewed, 16, shop.slug) { plan.sync } }
        later(@script.days - 2, 15, shop.slug) { front.invite(shop) }
      end

      # Some shops have connected their own systems, at addresses this process serves.
      def listen_for_events(shop, merchant_id)
        config = WebhookDispatcher::Config.from_env(ENV.to_h.merge("WEBHOOK_ALLOW_HTTP" => "1"))
        url = "#{ENV.fetch('DEMO_HOOKS_URL', 'http://127.0.0.1:4020')}/hooks/#{shop.slug}"
        later(@script.days - 5, 8, shop.slug) { WebhookDispatcher::Endpoints.create(@db, merchant_id:, url:, config:) }
      end

      def morning(day)
        at = @script.time(day, 5)
        return unless @script.past?(at)

        Timeline.at(at) { @settlement.settle }
        shops = Catalog::SHOPS.select { |s| s.rate.positive? && @actions.world.shops.key?(s.slug) }
        run(shops.map { |shop| [at + 600, shop.slug, -> { release(shop, day) }] })
        due = shops.select { |shop| @paydays.due?(shop, day) }
        run(due.map { |shop| [at + 3600, Paydays::LANE, -> { @paydays.pay(shop, day) }] })
      end

      def ask_for_payouts(day)
        @paydays.asks(day).each { |shop, ask| later(day, 11, Paydays::LANE) { @paydays.ask(shop, ask, day) } }
      end

      # The day before each one opens, choose which recent sale it is about.
      def open_cases(day)
        OPEN_CASES.each do |days_left, slug, ending, reason|
          next unless day == @script.days - days_left - 1

          recent = @sales[slug].select { |sold, sale| day - sold <= 30 && sale.amount >= 1500 }
          chosen = recent.sample(random: @rng) or next
          @sales[slug].delete(chosen)
          AfterSale.new(self, @actions, @rng, last_day: @script.days).dispute(chosen.last, day + 1, reason:, ending:)
        end
      end

      def release(shop, day)
        as_of = @day_started[day - SETTLE_DAYS] or return # sales whose card money has reached us
        released = Funds.release_pending(@db, merchant_id: @actions.world.shop(shop).fetch("merchant_id"),
                                              currency: Actions::CURRENCY, as_of:)
        hold_id = released && released["hold_id"] or return
        later(day + 30, 5, shop.slug) { Funds.release_hold(@db, actor: Actions::ACTOR, key: SecureRandom.uuid, hold_id:) }
      end

      def act(event, day)
        case event
        when Script::Transfer then give(event)
        when Script::CounterSale then follow(shopper.buy_at_counter(event), event, day)
        when Script::OrderAhead then serve(event, day)
        when Script::Purchase then follow(shopper.buy(event), event, day)
        end
      end

      def follow(sale, event, day) = AfterSale.new(self, @actions, @rng, last_day: @script.days).follow(sale, event, day)

      def serve(event, day)
        sale, id = shopper.order_ahead(event, @takeaway)
        if event.twist == "cancelled"
          Timeline.pass(180)
          @actions.refund(sale, sale.amount, "Item out of stock")
          @takeaway.cancel(id)
        else
          @takeaway.make(id, ends_at: @script.ends_at, rng: shopper.rng)
          follow(sale, event, day)
        end
      end

      # Everyone does one thing at a time. Guests are different people, and only queue for the same link.
      def lane(event)
        return "till" if [Script::CounterSale, Script::OrderAhead].include?(event.class) && event.buyer.guest?

        event.is_a?(Script::Purchase) && event.link ? event.link.slug : event.buyer.slug
      end

      # Each lane's thread keeps its own dice.
      def shopper
        Thread.current[:jwallet_demo_shopper] ||= Customer.new(@actions, rng: Random.new(@lock.synchronize do
          @rng.rand(1 << 30)
        end))
      end

      def give(transfer)
        short = transfer.amount - @actions.balance(transfer.buyer)
        return if short.positive? && !shopper.top_up(transfer.buyer, at_least: short)

        @actions.send_money(transfer.buyer, transfer.to, transfer.amount)
      rescue Identity::LimitExceeded
        nil # basic accounts may only send so much
      end

      # Runs [time, lane, work] items: lanes in parallel, one lane's items in order.
      def run(items)
        lanes = items.group_by { |_, lane, _| lane.sum % LANES }
        lanes.values.map { |lane| Thread.new { lane.sort_by(&:first).each { |at, _, work| attempt(at, work) } } }.each(&:join)
        raise "too many things went wrong while building the demo world" if mishaps > MAX_MISHAPS
      end

      def attempt(at, work)
        Timeline.at(at, &work)
      rescue StandardError => e
        @lock.synchronize { @mishaps += 1 }
        @log.call("demo: #{e.class}: #{e.message} (#{e.backtrace&.grep(%r{/demo/})&.first})")
      end
    end
  end
end
