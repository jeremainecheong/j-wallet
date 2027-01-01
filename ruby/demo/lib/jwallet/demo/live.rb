# frozen_string_literal: true

module Jwallet
  module Demo
    # Keeps the world going while someone watches: every few seconds a person
    # buys, tops up or sends money, through the same flows as history but now.
    # Nothing happens when nobody has looked for a minute.
    class Live
      WATCHED_FOR = 60
      PAUSE = 3.0..8.0
      HOUSEKEEPING = 60
      KEEP = 60
      THINKING = 15
      # Ines never runs out, however many visitors spend her money.
      POCKET_MONEY = { below: 300_00, top_up: 1_000_00 }.freeze
      # Of anything sold by the piece. The crowd leaves them to the visitors, and what those buy comes back within a
      # minute: a button on the example website must always have something behind it.
      LAST_FEW = 3
      # What each visitor is most likely to look at.
      HOME = { "merchant" => "fern-and-field" }.freeze

      def initialize(actions:, backdate:, log: ->(message) { warn message })
        @actions = actions
        @backdate = backdate
        @customer = Customer.new(actions)
        @log = log
        @takeaway = Takeaway.new(actions)
        @staff = Staff.new(@takeaway, crowd_ids: crowd.map { actions.id_of(it) })
        @rng = Random.new
        @events = []
        @next_id = 0
        @lock = Mutex.new
        @watched_until = Time.at(0)
        @role = nil
        @gift_due = Time.now + 45
        @housekept = Time.at(0)
        @opened = Time.now
      end

      def run
        @thread = Thread.new do
          until @stopped
            housekeep if Time.now - @housekept > HOUSEKEEPING
            step if watched?
            sleep(watched? ? @rng.rand(PAUSE) : 1)
          end
        end
      end

      def stop
        @stopped = true
        @thread&.join(20)
      end

      # A visitor is looking. Returns what happened after the event they saw last.
      def watch(role:, since:)
        @lock.synchronize do
          @watched_until = Time.now + WATCHED_FOR
          @role = role
          { "cursor" => @next_id, "events" => since ? @events.select { |e| e["id"] > since } : @events.last(8) }
        end
      end

      def watched? = Time.now < @watched_until

      def step
        @staff.work(role: @role)
        return if answer_ines

        case @rng.rand
        when ...0.72 then purchase
        when ...0.81 then top_up
        when ...0.89 then transfer
        when ...0.95 then use_pass
        else refund
        end
      rescue Identity::LimitExceeded, Ledger::InsufficientFunds
        nil
      rescue StandardError => e
        @log.call("demo live: #{e.class}: #{e.message}")
      end

      private

      # Ines asked somebody for money since the doors opened: they think about
      # it for a moment, and most of them pay.
      def answer_ines
        opened = @opened # the block below is Sequel's
        waiting = @actions.db[MoneyRequests::REQUESTS].where(requester_id: @actions.id_of(Catalog::INES), status: "OPEN")
                          .where { (created_at > opened) & (created_at < Time.now - THINKING) }
                          .where(payer_email: crowd.map(&:email)).order(:created_at).first or return
        paid = @rng.rand < 0.88 && pay_ines(waiting)
        MoneyRequests.decline(@actions.db, request_id: waiting[:id]) unless paid
        true
      end

      def pay_ines(request)
        friend = crowd.find { |buyer| buyer.email == request[:payer_email] }
        amount = request[:amount]
        @customer.top_up(friend, at_least: amount) if @actions.balance(friend) < amount
        @actions.pay_request(friend, request[:id])
        note("transfer", buyer: friend.name, to: Catalog::INES.name, amount:)
        true
      rescue Identity::LimitExceeded, Ledger::InsufficientFunds
        false
      end

      def purchase
        shop = pick_shop
        sale = counter_sale(shop) || order_ahead(shop) || @customer.buy(link_purchase(shop) || shelf_purchase(shop)) or return
        buyer, item, amount = sale.to_h.values_at(:buyer, :item, :amount)
        kind = { "CAPTURED" => "payment", "COMPLETED" => "payment", "AUTHORIZED" => "booking" }.fetch(sale.status, "declined")
        @last_sale = sale if kind == "payment"
        note(kind, buyer: buyer.name, shop: shop.name, item:, amount:, paid_by: sale.paid_by)
      end

      # One in three sales at the shop with a till is made over the counter.
      def counter_sale(shop)
        return if shop.slug != Catalog::TILL.shop || @rng.rand > 0.33

        stand = @actions.counter.crew.someone(@rng) or return
        @customer.buy_at_counter(Script.counter_sale(shop, crowd(shop), Time.now, @rng, stand))
      end

      # Nor when the store is closed, or a visitor paused it or changed its prices.
      def order_ahead(shop)
        return if shop.slug != Catalog::TILL.shop || @rng.rand > 0.25

        order = Script.order_ahead(shop, crowd, Time.now, @rng)
        sale, id = @customer.order_ahead(order, @takeaway, later: @rng.rand < 0.25)
        @staff.expect(id)
        sale
      rescue ::Store::Refused, ::Store::NotFound
        nil
      end

      def shelf_purchase(shop)
        item, amount = shop.products.sample(random: @rng)
        twist = @rng.rand < 0.05 ? "declined" : nil
        Script::Purchase.new(at: nil, buyer: crowd(shop).sample(random: @rng), shop:, item:, amount:, twist:)
      end

      # One in three sales at a shop with payment links comes from one of them.
      def link_purchase(shop)
        link = links.select { it.shop == shop.slug }.sample(random: @rng)
        return if link.nil? || @rng.rand > 0.33 || @actions.left_of(link)&.<=(LAST_FEW)

        buyer = @rng.rand < 0.6 ? Catalog::GUEST : crowd(shop).sample(random: @rng)
        Script::Purchase.new(at: nil, buyer:, shop:, item: link.title, amount: Catalog.price(link, @rng), twist: nil, link:)
      end

      def links = Catalog::LINKS.select { @actions.world.links.key?(it.slug) }

      def top_up
        buyer = crowd.sample(random: @rng)
        amount = [2000, 5000, 10_000].sample(random: @rng)
        note("topup", buyer: buyer.name, amount:) if @actions.top_up(buyer, amount)
      end

      def transfer
        from, to = crowd.select(&:verified?).sample(2, random: @rng)
        if @role == "buyer" && Time.now > @gift_due # now and then the visitor gets something
          from = Catalog::MAYA
          to = Catalog::INES
          @gift_due = Time.now + 180
        end
        amount = @rng.rand(2..9) * 250
        @customer.top_up(from, at_least: amount) if @actions.balance(from) < amount
        @actions.send_money(from, to, amount)
        note("transfer", buyer: from.name, to: to.name, amount:)
      end

      # Somebody comes in for today's newspaper, and the till says so.
      # Never one of a visitor's own.
      def use_pass
        id = @actions.ready_to_use(crowd).sample(random: @rng) or return purchase
        @actions.use_pass(id)
      end

      def refund
        sale = @last_sale or return
        @last_sale = nil
        @actions.refund(sale, sale.amount, Builder::REFUND_REASONS.sample(random: @rng))
        note("refund", buyer: sale.buyer.name, shop: sale.shop.name, item: sale.item, amount: sale.amount)
      end

      def pick_shop
        home = HOME[@role]
        return Catalog.shop(home) if home && @rng.rand < 0.55

        open = Catalog::SHOPS.select { |s| s.rate.positive? }
        open.max_by { |s| @rng.rand**(1 / s.rate) } # weighted by how busy each shop is
      end

      # Somebody who stopped coming to a shop stays away.
      def crowd(shop = nil) = shop ? Habits.around(Catalog.crowd, shop, 180) : Catalog.crowd

      def note(kind, **facts)
        @lock.synchronize do
          @next_id += 1
          @events << { "id" => @next_id, "kind" => kind, "at" => Time.now.to_i }.merge(facts.transform_keys(&:to_s))
          @events.shift while @events.size > KEEP
        end
      end

      def refill
        ines = Catalog::INES
        @actions.top_up(ines, POCKET_MONEY[:top_up]) if @actions.balance(ines) < POCKET_MONEY[:below]
      end

      def mind_the_counter
        @actions.counter.restock
        links.each { @actions.keep_on_sale(it, LAST_FEW) }
        @actions.counter.crew.change_over
        @actions.counter.crew.forgive if Demo.shared?
      end

      # Payouts made by the builder have no workflow of their own to notice
      # that the bank received them, so land them here. Webhooks for history
      # are still going out for a while after it is written.
      def housekeep
        @housekept = Time.now
        @backdate.date_deliveries
        refill if Demo.shared?
        mind_the_counter
        sent = @actions.db[Payouts::PAYOUTS].where(status: "TRANSFERRED").exclude(stripe_payout_id: nil).limit(50).all
        sent.each do |row|
          at_bank = @actions.stripe.get("payouts/#{row[:stripe_payout_id]}", {}, account: row[:stripe_account_id])
          @actions.land(Payouts.to_h(row)) if at_bank["status"] == "paid"
        end
      rescue StandardError => e
        @log.call("demo housekeeping: #{e.class}: #{e.message}")
      end
    end
  end
end
