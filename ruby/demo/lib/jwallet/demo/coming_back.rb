# frozen_string_literal: true

module Jwallet
  module Demo
    # The months in which Fern & Field asked its customers, wrote to them and
    # took notes. Runs once every order has its date: the figures come from
    # core's own Customers, the answers go through it too, and what the shop
    # sent is written down under the same rules (agreed, at most one a week).
    class ComingBack
      DAY = 86_400
      Words = Data.define(:days_ago, :audience, :title, :body, :link, :after_visits, :after_days) do
        def initialize(link: nil, after_visits: nil, after_days: nil, **) = super
        def automatic? = days_ago.is_a?(Range)
      end

      # Days before the visitor arrives. A range has been on by itself since then.
      WRITTEN = [
        Words.new(days_ago: 52, audience: "ALL", title: "The harvest box is here", link: "harvest-box",
                  body: "Fruit, honey and flowers from three farms nearby, packed this morning. We put a few aside for the " \
                        "people we know before they go on the shelf."),
        Words.new(days_ago: 30, audience: "LAPSED", title: "It has been a while",
                  body: "We have new shelves, a wall of seeds and the same creaky door. Come and say hello, there is a " \
                        "packet of poppies in it for you."),
        Words.new(days_ago: 9, audience: "ALL", title: "Make a wreath with us", link: "wreath-class",
                  body: "Iris is teaching wreaths on Saturday at 10 am. Twelve places, two hours and more flowers than is " \
                        "sensible."),
        Words.new(days_ago: (0..110), audience: "FIRST", after_days: 5, title: "It was good to meet you",
                  body: "Thank you for stopping by. The first visit is for looking around, the second is for the good shelf. " \
                        "Come and see us again."),
        Words.new(days_ago: (0..60), audience: "VISITS", after_visits: 10, title: "Ten visits already",
                  body: "Thank you for coming back again and again. Next time you are in, tell us your name and " \
                        "pick a card from the rack."),
        Words.new(days_ago: (0..26), audience: "LAPSED", title: "Your usual is waiting",
                  body: "We have not seen you for a while and hope all is well. We kept a few of your favourites back, " \
                        "whenever you feel like it.")
      ].freeze

      NOTES = ["Always the cedar soap. In before nine most days.", "Runs the pottery studio next door. Asks about trade prices.",
               "Allergic to lilies. Keep them away from the wrapping.", "Training for a marathon, buys honey by the case.",
               "Buys the plants for the whole office.", "Comes with a very polite dog called Biscuit."].freeze

      # What Ines said elsewhere. At Fern & Field she said yes to both.
      ELSEWHERE = { "northside-books" => true, "plum-harbor" => false }.freeze
      # Northside wrote to her two days ago, so there is one to read in her inbox.
      NORTHSIDE = Words.new(days_ago: 2, audience: "ALL", title: "New on the front table",
                            body: "Low Winter Sun is back from the binders, and we saved you a chair for Thursday's reading. " \
                                  "Doors at seven, tea from half past six.")

      def initialize(db:, admin:, world:, ends_at:)
        @db = db
        @admin = admin
        @world = world
        @ends_at = ends_at
      end

      def call
        shop = @world.shop(Habits::SHOP)
        id = shop.fetch("merchant_id")
        people = customers_of(id)
        people.each { |person| answer(id, person, *said(person)) }
        write(shop, WRITTEN)
        take_notes(id, shop.fetch("owner_id"))
        ELSEWHERE.each { |slug, messages| ask_ines(slug, messages) }
      end

      # The last days' messages, for PostRoom to deliver with everything else.
      def post(since:)
        sent = @admin[Customers::MESSAGES.as(:m)].join(Customers::CAMPAIGNS.as(:g), id: Sequel[:m][:campaign_id])
                                                 .where { Sequel[:m][:sent_at] > since }
                                                 .select(Sequel[:m][:id], :sent_at, :buyer_id, Sequel[:m][:merchant_id], :title,
                                                         :body, :payment_link_id, :shows_reward).all
        sent.each { |message| letter(message) }
      end

      private

      def customers_of(merchant_id)
        20.times { break if Customers.sync(@db, merchant_id:) }
        @db[Customers::PEOPLE].where(merchant_id:).order(:first_visit_at, :id).all
      end

      # Most people say yes to a shop they like. nil when they closed the page before answering.
      def said(person)
        return [true, true] if person[:buyer_id] == ines

        case Random.new(person[:buyer_id].delete("-").to_i(16) % 10_007).rand
        when ...0.72 then [true, true]
        when ...0.8 then [true, false]
        when ...0.92 then [false, false]
        end
      end

      def answer(merchant_id, person, shared = nil, messages = nil)
        return if shared.nil? || person[:visits].zero?

        Customers.choose(@db, buyer_id: person[:buyer_id], merchant_id:, shared:, messages:, source: "PAID")
        own = { merchant_id:, buyer_id: person[:buyer_id] }
        asked_at = person[:first_visit_at] + 45
        @admin[Customers::CONSENTS].where(own).update(updated_at: asked_at)
        @admin[Customers::CONSENT_LOG].where(own).update(created_at: asked_at)
      end

      def ask_ines(slug, messages)
        shop = @world.shops[slug] or return
        person = customers_of(shop.fetch("merchant_id")).find { it[:buyer_id] == ines } or return
        answer(shop.fetch("merchant_id"), person, true, messages)
        write(shop, [NORTHSIDE]) if messages
      end

      # Sends in the order it happened, so that the week of rest is kept.
      def write(shop, written)
        merchant_id = shop.fetch("merchant_id")
        people = readers(merchant_id)
        due = written.flat_map do |words|
          id = campaign(merchant_id, words, shop.fetch("owner_id"))
          people.filter_map { |person| (at = moment(words, person)) && [at, id, words, person] }
        end
        last = {}
        sent = due.sort_by(&:first).filter_map do |at, id, words, person|
          next if last[person[:id]] && at - last[person[:id]] < Customers::REST_DAYS * DAY

          last[person[:id]] = at
          { campaign_id: id, customer_id: person[:id], merchant_id:, buyer_id: person[:buyer_id], sent_at: at,
            occasion: occasion(words, id, person, at) }
        end
        @admin[Customers::MESSAGES].multi_insert(sent, slice: 200)
        last.each { |id, at| written_to(merchant_id, people.find { it[:id] == id }[:buyer_id], at) }
        count_what_followed(merchant_id)
      end

      # Those who agreed to messages, with the times they were in.
      def readers(merchant_id)
        agreed = @db[Customers::CONSENTS].where(merchant_id:, messages: true).select(:buyer_id)
        visits = @db[Customers::VISITS].where(merchant_id:, kept: true).order(:at).select_hash_groups(:buyer_id, :at)
        @db[Customers::PEOPLE].where(merchant_id:, buyer_id: agreed).all
                              .map { |person| person.merge(times: visits.fetch(person[:buyer_id], [])) }
      end

      def campaign(merchant_id, words, owner_id)
        at = days_before(words.automatic? ? words.days_ago.max : words.days_ago)
        code = words.link && @world.links.dig(words.link, "code")
        link = code && @db[PaymentLinks::TABLE].where(code:).get(:id)
        @admin[Customers::CAMPAIGNS].returning(:id).insert(
          merchant_id:, kind: words.automatic? ? "AUTOMATIC" : "ONCE", audience: words.audience, after_visits: words.after_visits,
          after_days: words.after_days, shows_reward: words.automatic?,
          title: words.title, body: words.body, payment_link_id: link, status: words.automatic? ? "ON" : "DONE",
          created_by: "user:#{owner_id}", created_at: at, done_at: (at + 4 unless words.automatic?)
        ).first[:id]
      end

      # When these words reached this person, or nil when they never did.
      def moment(words, person)
        times = person[:times]
        return by_itself(words, times) if words.automatic?

        at = days_before(words.days_ago)
        before = times.take_while { it < at }
        return if before.empty? || (words.audience == "LAPSED" && before.last > at - lapsed_after)

        at + 2
      end

      def by_itself(words, times)
        on = days_before(words.days_ago.max)
        ats = case words.audience
              when "VISITS" then [times[words.after_visits - 1]&.+((Customers::Delivery::AFTER_VISIT_MINUTES * 60) + 300)]
              when "FIRST" then quiet_after(times.first(2), words.after_days * DAY)
              else times.each_cons(2).flat_map { quiet_after(it, lapsed_after) } + quiet_after(times.last(1), lapsed_after)
              end
        ats.compact.find { it > on && it < @ends_at }
      end

      # The moment this long after a visit, unless the next one came first.
      def quiet_after(visits, time)
        at, following = visits
        at && (following.nil? || following > at + time) ? [at + time] : []
      end

      def occasion(words, id, person, at)
        return id unless words.automatic?

        case words.audience
        when "VISITS" then "VISITS/#{words.after_visits}"
        when "FIRST" then "FIRST"
        else "LAPSED/#{person[:times].count { it < at }}"
        end
      end

      def written_to(merchant_id, buyer_id, at)
        @admin[Customers::CONSENTS].where(merchant_id:, buyer_id:).update(last_message_at: at)
      end

      def count_what_followed(merchant_id)
        @db[Customers::VISITS].where(merchant_id:).select_map(:order_id).each_slice(500) do |order_ids|
          @db[Customers::Sync::FOLLOWED_SQL, { order_ids: }].update
        end
      end

      def take_notes(merchant_id, owner_id)
        known = @db[Customers::CONSENTS].where(merchant_id:, shared: true).exclude(buyer_id: ines).select(:buyer_id)
        people = @db[Customers::PEOPLE].where(merchant_id:, buyer_id: known).reverse(:visits, :id).limit(NOTES.size).all
        people.zip(NOTES) do |person, body|
          note = Customers.add_note(@db, merchant_id:, customer_id: person[:id], written_by: owner_id, body:)
          @admin[Customers::NOTES].where(id: note[:id]).update(created_at: person[:last_visit_at] - (person[:visits] * 7200))
        end
      end

      def letter(message)
        merchant_id, buyer_id = message.values_at(:merchant_id, :buyer_id)
        link = message[:payment_link_id] && @db[PaymentLinks::TABLE].where(id: message[:payment_link_id]).get(:code)
        data = { merchant: Merchants.find!(@db, merchant_id)[:name], title: message[:title], body: message[:body],
                 stop_code: @db[Customers::CONSENTS].where(merchant_id:, buyer_id:).get(:stop_code),
                 name: Identity.first_names(@db, [buyer_id])[buyer_id], link_code: link,
                 reward: (Rewards.waiting(@db, merchant_id:, buyer_ids: [buyer_id])[buyer_id] if message[:shows_reward]) }.compact
        to = @db[BuyerAccounts::ACCOUNTS].where(buyer_id:).get(:email)
        Jwallet::Shared::Db.transaction(@admin) do
          Mailer.enqueue(@admin, template: "shop_message", to:, data:, dedupe_key: "shop_message/#{message[:id]}",
                                 owner: "buyer:#{buyer_id}")
        end
        @admin[Mailer::Queue::TABLE].where(dedupe_key: "shop_message/#{message[:id]}").update(created_at: message[:sent_at])
      end

      def days_before(days) = @ends_at - (days * DAY)
      def lapsed_after = Customers::LAPSED_DAYS * DAY
      def ines = @ines ||= @world.buyer(Catalog::INES).fetch("buyer_id")
    end
  end
end
