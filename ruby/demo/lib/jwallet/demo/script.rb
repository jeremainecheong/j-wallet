# frozen_string_literal: true

module Jwallet
  module Demo
    # The story: who does what, when. Pure and repeatable: the same seed and
    # end time give the same script, and nothing here touches a database.
    #
    # The script decides what people set out to do. What happens because of it
    # (a refund days later, a payout, a top-up when a wallet runs low) is
    # decided by the Builder as it plays the story.
    class Script
      DAY = 86_400
      # Saturday is the busiest day, Tuesday the slowest.
      WEEKDAYS = [0.95, 0.8, 0.75, 0.9, 1.0, 1.25, 1.4].freeze # Sunday first

      # link is the payment link it was bought from, if any.
      Purchase = Data.define(:at, :buyer, :shop, :item, :amount, :twist, :link) do
        def initialize(link: nil, **) = super
      end
      # basket is [[name, price], ...]; tax and tip are on top of it. stand says at which till and by whom (Rota::Stand).
      CounterSale = Data.define(:at, :buyer, :shop, :basket, :tip, :twist, :stand) do
        def item = basket.map(&:first).tally.map { |name, count| count > 1 ? "#{count} #{name}" : name }.join(", ")
        def due = basket.sum(&:last) + Catalog.counter_tax(basket)
        def amount = due + tip
      end
      # Ordered ahead in the online store.
      OrderAhead = Data.define(:at, :buyer, :shop, :basket, :twist) do
        def item = basket.map(&:first).tally.map { |name, count| count > 1 ? "#{count} #{name}" : name }.join(", ")
        def amount = basket.sum(&:last) + Catalog.counter_tax(basket)
      end
      Transfer = Data.define(:at, :buyer, :to, :amount)

      attr_reader :ends_at, :days, :utc_offset

      # Somebody buys one to three things over the counter, and may leave a tip.
      def self.counter_sale(shop, crowd, at, rng, stand = nil)
        buyer = crowd.empty? || rng.rand < 0.3 ? Catalog::GUEST : crowd.sample(random: rng)
        basket = Array.new([1, 1, 2, 2, 3].sample(random: rng)) { Catalog::TILL.items.sample(random: rng) }
        tip = basket.sum(&:last) * [0, 0, 0, 10, 15, 20].sample(random: rng) / 100
        CounterSale.new(at:, buyer:, shop:, basket:, tip:, twist: rng.rand < 0.02 ? "refunded" : nil, stand:)
      end

      # The same basket ordered ahead, without a tip.
      def self.order_ahead(shop, crowd, at, rng)
        sale = counter_sale(shop, crowd, at, rng)
        twist = { 0 => "refunded", 1 => "cancelled" }[rng.rand(30)]
        OrderAhead.new(at:, buyer: sale.buyer, shop:, basket: sale.basket, twist:)
      end

      # How often a regular comes, next to the least keen one: once for most, up to eight times for a few. Always the same
      # for the same person and shop.
      def self.keenness(buyer, shop) = [Random.new((buyer.slug.sum * 31) + shop.slug.sum).rand**-0.8, 8.0].min

      # utc_offset is the audience's, in seconds, so shops are busy during its day.
      def initialize(ends_at:, days: 180, seed: 20_260_401, scale: 1.0, utc_offset: 0)
        @ends_at = ends_at.to_i
        @days = days
        @seed = seed
        @scale = scale
        @utc_offset = utc_offset
        @last_midnight = @ends_at - ((@ends_at + utc_offset) % DAY)
      end

      # Local midnight at the start of day n; day `days` is today.
      def midnight(day) = @last_midnight - ((days - day) * DAY)
      def time(day, hour, minute = 0) = Time.at(midnight(day) + (hour * 3600) + (minute * 60))
      def day(moment) = (moment.to_i - midnight(0)) / DAY
      def past?(moment) = moment.to_i < ends_at

      def shops_opening(day) = Catalog::SHOPS.select { |s| on_stage(s.opens) == day }
      def links_opening(day) = Catalog::LINKS.select { |link| on_stage(link.opens) == day }
      def till_opens?(day) = on_stage(Catalog::TILL.opens) == day
      def places_opening(day) = Catalog::TILL.places.select { |place| on_stage(place.opens) == day }
      def shifts(day) = places(day).flat_map { |place| Rota.shifts(self, place, day) }.select { |shift| past?(shift.from) }
      def till_open? = on_stage(Catalog::TILL.opens) <= days
      def store_opens?(day) = on_stage(Takeaway::OPENS) == day
      def store_open? = on_stage(Takeaway::OPENS) <= days
      def buyers_joining(day) = Catalog.buyers.select { |b| on_stage(b.joins) == day }

      # Everything people set out to do on a day, in order.
      def events(day)
        rng = Random.new(@seed + day)
        events = purchases(day, rng) + a_day_for_ines(day, rng) + transfers(day, rng) + link_sales(day) + counter_sales(day)
        events.concat(orders_ahead(day))
        events.concat(last_hour(rng)) if day == days
        events.select { |e| past?(e.at) }.sort_by(&:at)
      end

      private

      # Joining days are written for a 180-day story; shorter ones squeeze them in.
      def on_stage(day) = day * days / 180
      def around(crowd, shop, day) = Habits.around(crowd, shop, day * 180 / days)

      def purchases(day, rng)
        open = Catalog::SHOPS.select { |s| s.rate.positive? && on_stage(s.opens) < day }
        crowd = Catalog.crowd.select { |b| on_stage(b.joins) < day }
        return [] if crowd.empty?

        open.flat_map do |shop|
          expected = shop.rate * popularity(shop, day) * WEEKDAYS[Time.at(midnight(day) + @utc_offset).utc.wday] * @scale
          around = around(crowd, shop, day)
          Array.new(poisson(expected, rng)) { purchase(shop, pick_buyer(shop, around, rng), moment(shop, day, rng), rng) }
        end
      end

      # Its own dice, so that a new link does not rewrite everybody else's story.
      def link_sales(day)
        rng = Random.new(@seed + day + 100_000)
        crowd = Catalog.crowd.select { |b| on_stage(b.joins) < day }
        Catalog::LINKS.select { |link| on_stage(link.opens) < day }.flat_map do |link|
          Array.new(poisson(link.rate * @scale, rng)) do
            link_sale(link, around(crowd, Catalog.shop(link.shop), day), moment(Catalog.shop(link.shop), day, rng), rng)
          end
        end
      end

      # Its own dice too. Today the till has been busy in the last hour, whatever the time.
      def counter_sales(day)
        rng = Random.new(@seed + day + 200_000)
        shop = Catalog.shop(Catalog::TILL.shop)
        crowd = around(Catalog.buyers.select { |b| on_stage(b.joins) < day } - [Catalog::INES], shop, day)
        places(day).flat_map do |place|
          shifts = Rota.shifts(self, place, day)
          times = Array.new(poisson(place.rate * @scale, rng)) { moment(shop, day, rng) }
          times += Array.new(4) { |i| Time.at(ends_at - (700 * (i + 1)) - rng.rand(300)) } if day == days
          times.map { |at| Script.counter_sale(shop, crowd, at, rng, Rota.on_duty(shifts, at, rng)) }
        end
      end

      # Its own dice as well. A few of today's are still being made when the visitor arrives.
      def orders_ahead(day)
        return [] unless on_stage(Takeaway::OPENS) < day

        rng = Random.new(@seed + day + 300_000)
        shop = Catalog.shop(Catalog::TILL.shop)
        crowd = Catalog.crowd.select { |b| on_stage(b.joins) < day }
        times = Array.new(poisson(Takeaway::RATE * @scale, rng)) { moment(shop, day, rng) }
        times += [90, 200, 420, 560, 780].map { |ago| Time.at(ends_at - ago) } if day == days
        times.map { |at| Script.order_ahead(shop, crowd, at, rng) }
      end

      def places(day) = Catalog::TILL.places.select { |place| on_stage(place.opens) < day }

      # Most people who scan a code are passing by and have no account.
      def link_sale(link, crowd, at, rng)
        buyer = crowd.empty? || rng.rand < 0.6 ? Catalog::GUEST : crowd.sample(random: rng)
        twist = "refunded" if link.amount && rng.rand < 0.03
        amount = Catalog.price(link, rng)
        Purchase.new(at:, buyer:, shop: Catalog.shop(link.shop), item: link.title, amount:, twist:, link:)
      end

      # The visitor's own account: something most weeks, always from shops she likes.
      def a_day_for_ines(day, rng)
        ines = Catalog::INES
        open = ines.favourites.map { |slug| Catalog.shop(slug) }.select { |s| on_stage(s.opens) < day }
        return [] if day <= on_stage(ines.joins) || open.empty? || rng.rand > 0.4

        shop = open.sample(random: rng)
        [purchase(shop, ines, moment(shop, day, rng), rng).with(twist: rng.rand < 0.06 ? "refunded" : nil)]
      end

      # A shop starts small, grows for about four months and has better and worse weeks.
      def popularity(shop, day)
        age = (day - on_stage(shop.opens)).to_f / days
        growth = 0.35 + (0.75 * (1 - Math.exp(-3 * age)))
        season = 1 + (0.12 * Math.sin((day + shop.slug.sum) / 9.0))
        growth * season
      end

      # Two in three sales go to regulars, and most of those to the few who are always there.
      def pick_buyer(shop, crowd, rng)
        regulars = crowd.select { |b| b.favourites.include?(shop.slug) }
        return crowd.sample(random: rng) if regulars.empty? || rng.rand >= 0.66

        weighted(regulars.map { |b| [b, Script.keenness(b, shop)] }, rng)
      end

      def purchase(shop, buyer, at, rng)
        item, price = weighted_item(shop, rng)
        Purchase.new(at:, buyer:, shop:, item:, amount: price, twist: twist(rng))
      end

      # Cheaper things sell more often.
      def weighted_item(shop, rng) = weighted(shop.products.map { |product| [product, 1.0 / Math.sqrt(product.last)] }, rng)

      def twist(rng)
        case rng.rand
        when ...0.03 then "abandoned"
        when ...0.065 then "declined"
        when ...0.12 then "refunded"
        when ...0.13 then "disputed"
        end
      end

      def transfers(day, rng)
        crowd = (Catalog.buyers - [Catalog::WREN]).select { |b| on_stage(b.joins) < day }
        senders = crowd.select(&:can_send?)
        return [] if senders.size < 3

        Array.new(poisson(1.8 * @scale * crowd.size / Catalog.buyers.size, rng)) do
          from = senders.sample(random: rng)
          to = (senders - [from]).sample(random: rng)
          Transfer.new(at: Time.at(midnight(day) + rng.rand((9 * 3600)..(22 * 3600))), buyer: from, to:, amount: gift(rng))
        end
      end

      def gift(rng) = rng.rand < 0.7 ? rng.rand(2..16) * 500 : rng.rand(650..6800)

      # However early in the day the demo starts, the last hour was busy.
      def last_hour(rng)
        shops = [Catalog.shop("fern-and-field")] + Catalog::SHOPS.select { |s| s.rate > 1 }.sample(4, random: rng)
        shops.each_with_index.map do |shop, i|
          at = Time.at(ends_at - (3400 / (i + 1)) - rng.rand(60..240))
          purchase(shop, pick_buyer(shop, around(Catalog.crowd, shop, days), rng), at, rng).with(twist: nil)
        end
      end

      def moment(shop, day, rng)
        Time.at(midnight(day) + (weighted(Catalog::HOURS.fetch(shop.hours), rng) * 3600) + rng.rand(3600))
      end

      def weighted(pairs, rng)
        roll = rng.rand * pairs.sum(&:last)
        pairs.each { |value, weight| return value if (roll -= weight).negative? }
        pairs.last.first
      end

      def poisson(mean, rng)
        limit = Math.exp(-mean)
        count = 0
        product = rng.rand
        while product > limit
          count += 1
          product *= rng.rand
        end
        count
      end
    end
  end
end
