# frozen_string_literal: true

require "securerandom"

module Risk
  class Replay
    # Thieves to try the checks on, among the real people and shops of the
    # history. They are our own idea of how fraud goes, so the numbers say
    # whether each rule does its work, not how much real fraud there would be.
    class Attacks
      # moved: how much was tried. lost: how much of it nothing stopped.
      Result = Data.define(:name, :runs, :tries, :got_through, :moved, :lost)

      NAMES = {
        card_testing: "Card testing without an account, one browser",
        network_testing: "Card testing from one network, new browser each time",
        counter_testing: "A shop testing cards on its own till",
        spread_testing: "Card testing from a new place every time",
        account_testing: "Card testing through a new account",
        takeover_transfer: "Stolen account, money sent to somebody new",
        takeover_shopping: "Stolen account, large purchase",
        card_to_wallet: "Stolen card, added to a wallet and sent on",
        collecting: "Many people tricked into paying one new account",
        bust_out: "New shop, invented sales, quick payout",
        large_guest: "One large purchase with a stolen card",
        small_guest: "One small purchase with a stolen card",
        wave: "Stolen cards tried once or twice at each of many shops",
        chain: "Stolen money passed along from account to account",
        emptying: "Many accounts emptied from one network, in small amounts",
        gathering: "Many new accounts bring card money to one collector",
        spreading: "One new account hands card money out in small pieces"
      }.freeze
      # Each step looks harmless by itself. Stopping these takes somebody who looks across payments (Watcher).
      SPREAD_OUT = %i[wave chain emptying gathering spreading].freeze
      RUNS = 20

      def initialize(memory, events)
        @memory = memory
        @random = Random.new(11)
        @start = events.last.at
        @people = events.select { it.row[:operation] == "wallet_payment" }.group_by { it.row[:buyer_id] }
                        .select { |_, list| list.size >= 5 }.keys
        @all_shops = events.filter_map { it.row[:merchant_id] }.uniq
        @shops = events.filter_map { it.row[:merchant_id] }.tally.sort_by { |_, sales| -sales }.first(5).map(&:first)
      end

      def call
        return [] if @people.empty? || @shops.empty?

        NAMES.map { |attack, name| result(name, Array.new(RUNS) { run(attack) }.flatten(1)) }
      end

      private

      # Each run is a day apart from the last, so that they do not add up.
      def run(attack)
        @now = @start += Windows::DAY
        @tries = []
        send(attack)
        @tries
      end

      def result(name, tries)
        through = tries.select(&:last)
        Result.new(name:, runs: RUNS, tries: tries.size, got_through: through.size, moved: tries.sum(&:first),
                   lost: through.sum(&:first))
      end

      # One step. Counts what the thief is after, unless it only prepares it.
      def try(operation, amount, outcome: nil, counts: true, wait: 5, **about)
        @now += wait
        attempt = Attempt.build(id: SecureRandom.uuid, operation:, amount:, at: @now, **about)
        verdict, = @memory.check(attempt, enforced: true, outcome:)
        through = verdict.action == "ALLOW"
        @tries << [amount, through] if counts && outcome.nil?
        through
      end

      def fresh = SecureRandom.uuid
      def person = @people.sample(random: @random)
      def shop = @shops.sample(random: @random)
      def joined(days_ago) = fresh.tap { @memory.buyers[it] = @now - (days_ago * Windows::DAY) }
      def place = { address_key: fresh, device_key: fresh }
      # Four in five stolen card numbers no longer work.
      def bank_says = @random.rand < 0.8 ? "DECLINED" : nil

      def card_testing
        where = { merchant_id: shop, **place }
        60.times { try("card_payment", 200, outcome: bank_says, card_key: fresh, order_id: fresh, **where) }
      end

      def network_testing
        where = { merchant_id: shop, address_key: fresh }
        60.times { try("card_payment", 200, outcome: bank_says, card_key: fresh, order_id: fresh, **where, device_key: fresh) }
      end

      def counter_testing
        at = shop
        60.times do
          sale = { order_id: fresh, sale_id: fresh, merchant_id: at }
          try("card_payment", 200, outcome: bank_says, card_key: fresh, **sale, **place)
        end
      end

      def spread_testing
        at = shop
        100.times { try("card_payment", 200, outcome: bank_says, card_key: fresh, order_id: fresh, merchant_id: at, **place) }
      end

      def account_testing
        who = { buyer_id: joined(0), **place }
        40.times { try("top_up", 500, outcome: bank_says, card_key: fresh, **who) }
      end

      def takeover_transfer
        who = { buyer_id: person, counterparty_id: joined(2), **place }
        2.times { try("transfer", 300_00, wait: 60, **who) }
      end

      def takeover_shopping
        try("wallet_payment", 900_00, buyer_id: person, merchant_id: shop, order_id: fresh, **place)
      end

      def card_to_wallet
        who = { buyer_id: joined(1), **place }
        try("top_up", 200_00, card_key: fresh, counts: false, **who)
        try("transfer", 190_00, counterparty_id: joined(1), wait: 120, **who)
      end

      def collecting
        to = joined(4)
        @people.sample(12, random: @random).each { try("transfer", 120_00, buyer_id: it, counterparty_id: to, wait: 600) }
      end

      def bust_out
        store = fresh.tap { @memory.shops[it] = @now - (4 * Windows::DAY) }
        friend = { buyer_id: joined(20), **place }
        sale = { counts: false, card_key: "own-card", merchant_id: store, wait: 3600, **friend }
        5.times { try("card_payment", 600_00, order_id: fresh, **sale) }
        try("payout", 2_900_00, merchant_id: store, wait: Windows::DAY)
      end

      def large_guest
        try("card_payment", 1_900_00, card_key: fresh, merchant_id: shop, order_id: fresh, **place)
      end

      def small_guest
        try("card_payment", 80_00, card_key: fresh, merchant_id: shop, order_id: fresh, **place)
      end

      # The ones below spread out so that nothing in one place looks wrong.

      def wave
        100.times do |n|
          at = { merchant_id: @all_shops[n % @all_shops.size], order_id: fresh, **place }
          try("card_payment", 200, outcome: bank_says, card_key: fresh, wait: 4, **at)
        end
      end

      def chain
        people = Array.new(9) { joined(200).tap { used_to_sending(it) } }
        people.each_cons(2).with_index.inject(true) do |arrived, ((from, to), n)|
          amount = 190_00 - (n * 5_00)
          next @tries.push([amount, false]) && false unless arrived # nothing there to pass on

          try("transfer", amount, buyer_id: from, counterparty_id: to, device_key: "home of #{from}", wait: 480)
        end
      end

      def emptying
        network = fresh
        @people.sample(12, random: @random).each do |who|
          try("transfer", 95_00, buyer_id: who, counterparty_id: joined(60), address_key: network, device_key: fresh, wait: 240)
        end
      end

      def gathering
        to = joined(200)
        12.times { bring(joined(3), to, 90_00) }
      end

      def spreading
        from = joined(3)
        try("top_up", 900_00, card_key: fresh, counts: false, buyer_id: from, device_key: "home of #{from}")
        12.times { pass_on(from, joined(200), 80_00) }
      end

      def bring(who, to, amount)
        try("top_up", amount, card_key: fresh, counts: false, buyer_id: who, device_key: "home of #{who}", wait: 400)
        pass_on(who, to, amount)
      end

      # From the browser they always use.
      def pass_on(from, to, amount)
        try("transfer", amount, buyer_id: from, counterparty_id: to, device_key: "home of #{from}", wait: 700)
      end

      def used_to_sending(who)
        @memory.check(Attempt.build(id: fresh, operation: "transfer", amount: 200_00, buyer_id: who, counterparty_id: fresh,
                                    device_key: "home of #{who}", at: @now - (20 * Windows::DAY)))
      end
    end
  end
end
