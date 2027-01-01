# frozen_string_literal: true

module Jwallet
  module Demo
    # Two days of people who are up to no good, and some who only look like it,
    # through the real checks: what a shop sees stopped, and what waits for
    # Nadia at the operations desk. Played once the history has its real dates,
    # because the checks read them.
    class Trouble
      HOUR = 3600
      TRIED = "Olive oil soap"
      WORTHLESS = Array.new(5) { |i| "pm_card_stolen_#{i}" }.freeze # after those the bank declined
      # What each takes along, a little less every time.
      PASSED = [240_00, 235_00, 230_00].freeze
      PATIENCE = 20 # seconds

      def initialize(actions, ends_at, desk:, log: ->(message) { warn message })
        @actions = actions
        @db = actions.db
        @ends_at = ends_at
        @desk = desk # signs the operator in and returns their session token
        @log = log
      end

      def play
        Risk.with_mode("enforce") do
          scene(40) { card_testing }
          scene(31) { two_bikes }
          scene(26) { carried_off_account }
          scene(24) { lessons }
          scene(3) { banquet }
          scene(0.8) { doubtful_transfer }
          scene(0.4) { passed_along }
        end
      end

      private

      # The empty transaction ties what is written outside of one to this moment.
      def scene(hours_ago)
        Timeline.at(Time.at(@ends_at - (hours_ago * HOUR))) do
          Jwallet::Shared::Db.transaction(@db) { nil }
          yield
          Risk.flush
        end
      rescue StandardError => e
        @log.call("demo: trouble: #{e.class}: #{e.message} (#{e.backtrace&.grep(%r{/demo/})&.first})")
      end

      # Somebody tries stolen card numbers on the cheapest thing at Fern & Field.
      def card_testing
        shop = Catalog.shop(Door::MERCHANT)
        price = shop.products.to_h.fetch(TRIED)
        cards = ["pm_card_chargeDeclinedExpiredCard", *Actions::DECLINES, *WORTHLESS]
        from("card-tester") do
          cards.each { |card| guest(shop, TRIED, price, card) }
        end
      end

      # A large sale to a stranger, which turns out to be just that.
      def two_bikes
        shop = Catalog.shop("kestrel-cycles")
        sale = from("wedding-gift") { guest(shop, "Kestrel Two city bike, a pair", 1_780_00, "pm_card_visa") } or return
        Timeline.pass(50 * 60)
        decide(sale, approve: true, note: "The shop knows them. Two bikes as a wedding present.")
      end

      # The other one is still waiting when the visitor arrives.
      def banquet
        from("office-manager") { guest(Catalog.shop("plum-harbor"), "Dinner plates, set of eighty", 1_640_00, "pm_card_amex") }
      end

      def carried_off_account
        victim, _, stranger = people
        from("somebody-else") { refused { send_money(victim, stranger, 380_00) } }
        Timeline.pass(35 * 60)
        decide(nil, approve: false, note: "They were asleep, and never heard of this person.", remember: %w[device])
      end

      def doubtful_transfer
        _, sender, stranger = people
        from("new-laptop") do
          2.times do
            refused { send_money(sender, stranger, 640_00) }
            Timeline.pass(240)
          end
        end
      end

      # Stolen money goes from one account to the next, each time to somebody new. No single transfer looks
      # wrong. Whoever watches all of them (python/fraud_watch) sees the chain, and its end does not get away.
      def passed_along
        chain = strangers(PASSED.size + 2)
        chain.each_cons(2).zip(PASSED).first(PASSED.size).each do |(sender, recipient), amount|
          at_home(sender) { send_money(sender, recipient, amount) }
          Timeline.pass(6 * 60)
        end
        Risk.flush
        return unless noticed?(@actions.id_of(chain[-2]))

        at_home(chain[-2]) { refused { send_money(chain[-2], chain[-1], 225_00) } }
      end

      # It takes about a second. Without Flink running nobody ever does.
      def noticed?(buyer_id)
        PATIENCE.times do
          return true if @db[Risk::Findings::TABLE].where(value: buyer_id).any?

          sleep 1
        end
        @log.call("demo: trouble: nobody noticed the money being passed along")
        false
      end

      # What the desk wrote down for next time.
      def lessons
        token = @desk.call
        conditions = [at_least("amount", 300_00), at_most("recipient_age_days", 7)]
        RiskDesk.add_rule(@db, token:, rule: { name: "Large transfers to accounts opened this week", operation: "transfer",
                                               action: "HOLD", conditions: })
        RiskDesk.add_entry(@db, token:, kind: "buyer", value: Catalog::MAYA.email, trust: true,
                                note: "Sends to many new people for their charity. We checked.")
      end

      def at_least(signal, value) = { "signal" => signal, "op" => "at_least", "value" => value }
      def at_most(signal, value) = { "signal" => signal, "op" => "at_most", "value" => value }

      # Two customers with a history and somebody neither has ever sent money to.
      def people
        @people ||= begin
          first, second = crowd.first(2)
          sent = sent_by([first, second])
          [first, second, crowd.drop(2).find { |buyer| !sent.include?(@actions.wallet_of(buyer)) }]
        end
      end

      def crowd
        Catalog.crowd.select { |buyer| buyer.verified? && @actions.world.buyers.key?(buyer.slug) } - [Catalog::MAYA]
      end

      def sent_by(buyers)
        @db[Sequel[:wallet][:transfers]].where(from_wallet_id: buyers.map { @actions.wallet_of(it) }).select_map(:to_wallet_id)
      end

      # People with a history, none of whom ever sent the next one money.
      def strangers(count)
        known = crowd - people
        known.each_with_object([known.first]) do |buyer, line|
          return line if line.size == count

          line << buyer unless line.include?(buyer) || sent_by([line.last]).include?(@actions.wallet_of(buyer))
        end
      end

      # Everybody has a browser they always use; this is not it.
      def send_money(from, to, amount)
        Risk.signed_in(@db, buyer_id: @actions.id_of(from), device: "home:#{from.slug}")
        short = amount - @actions.balance(from)
        Risk.with_mode("off") { @actions.top_up(from, short.ceil(-3)) } if short.positive?
        @actions.send_money(from, to, amount)
      end

      def guest(shop, item, amount, card)
        Timeline.pass(20)
        order_id = @actions.order(shop, item, amount)
        refused { @actions.pay_as_guest(shop, item, order_id, amount, card) }.tap { Risk.flush }
      end

      # nil when the checks said no, which is the point of most of these.
      def refused
        yield
      rescue Risk::Refused
        nil
      end

      def from(place, &) = Risk.with_origin(Risk::Origin.new(address: "demo:#{place}", device: "demo:#{place}"), &)

      def at_home(buyer, &)
        Risk.with_origin(Risk::Origin.new(address: "demo:home:#{buyer.slug}", device: "home:#{buyer.slug}"), &)
      end

      def decide(sale, approve:, note:, remember: [])
        open = @db[Risk::Reviews::TABLE].where(status: "OPEN")
        open = open.where(order_id: sale.order_id) if sale
        review_id = open.reverse(:created_at).get(:id) or return
        RiskDesk.decide(@db, token: @desk.call, review_id:, approve:, note:, remember:)
      end
    end
  end
end
