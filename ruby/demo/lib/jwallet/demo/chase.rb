# frozen_string_literal: true

module Jwallet
  module Demo
    # Stolen money on the run, for /demo/thief: from the account it is taken out of through three others, a moment at each. Core
    # looks at every transfer by itself and finds nothing wrong. Flink sees all of them (python/fraud_watch), and the fourth is
    # stopped. The names stay, the accounts are new each time, because the pattern is about money that goes to somebody new.
    class Chase
      NAMES = ["Nora Whitfield", "Milo Brandt", "Tess Okafor", "Ravi Lindqvist", "June Castellano"].freeze
      # Each keeps a little for the trouble.
      AMOUNTS = [240_00, 235_00, 230_00, 225_00].freeze
      UNSEEN = 3 # transfers before anybody can know
      ACTOR = "demo:chase"
      # Between two transfers, for those who watch.
      PAUSE = 0.9
      # Flink answers in about a second. After this long it is not there.
      PATIENCE = 12
      LOOK_EVERY = 0.025

      attr_reader :id

      def initialize(db:, pause: PAUSE, patience: PATIENCE, log: ->(message) { warn message })
        @db = db
        @pause = pause
        @patience = patience
        @log = log
        @id = SecureRandom.hex(16)
        @hops = []
        @started = clock
        @at = Time.now.to_i
      end

      def run
        people = NAMES.map.with_index { |name, i| join(name, i) }
        AMOUNTS.first(UNSEEN).each_with_index do |amount, i|
          send_on(people, i, amount)
          sleep(@pause) unless i == UNSEEN - 1
        end
        return unless noticed?(people[UNSEEN])

        sleep(@pause)
        send_on(people, UNSEEN, AMOUNTS.last)
      rescue StandardError => e
        @log.call("demo: chase: #{e.class}: #{e.message}")
      ensure
        @over = true
      end

      def over? = @over || false

      # Times are milliseconds since it began.
      def to_h
        { id:, at: @at, over: over?, names: NAMES, amounts: AMOUNTS, stops_at: Risk::Judge::HOLD_AT, hops: @hops.dup, found: @found }
      end

      private

      Person = Data.define(:id, :wallet_id)

      def join(name, index)
        buyer_id = SecureRandom.uuid
        first_name, last_name = name.split
        same = { actor: ACTOR, key: "#{@id}-join-#{index}" }
        wallet_id = Wallet.open(@db, owner_id: buyer_id, currency: "USD")
        Identity.submit_profile(@db, **same, buyer_id:, first_name:, last_name:, country: "US")
        Identity.verify_for_test(@db, **same, buyer_id:)
        Wallet.fund_for_test(@db, **same, wallet_id:, amount: usd(AMOUNTS.first)) if index.zero?
        Person.new(id: buyer_id, wallet_id:)
      end

      def send_on(people, index, amount)
        from, to = people[index, 2]
        began = clock
        went = transfer(from, to, amount, key: "#{@id}-#{index}")
        took = clock - began
        @sent = clock
        Risk.flush
        check = @db[Sequel[:risk][:assessments]].where(buyer_id: from.id, operation: "transfer").select(:id, :score).first!
        put_away(check[:id]) unless went
        @hops += [{ at: ms(began - @started), took: ms(took), points: check[:score], went: }]
      end

      # The demo lets everybody through because its visitors share accounts. These five are nobody's.
      def transfer(from, to, amount, key:)
        wallets = { from_wallet_id: from.wallet_id, to_wallet_id: to.wallet_id }
        Risk.enforcing { Wallet.transfer(@db, actor: ACTOR, key:, amount: usd(amount), **wallets) }
        true
      rescue Risk::Refused
        false
      end

      # So that the operations desk does not fill up with visitors' thieves.
      def put_away(assessment_id)
        @db[Risk::Reviews::TABLE].where(assessment_id:).select_map(:id).each do |review_id|
          Risk::Reviews.close!(@db, review_id, "A visitor of the demo played this")
        end
      end

      def noticed?(person)
        until clock - @sent > @patience
          if @db[Risk::Findings::TABLE].where(pattern: "passed_along", kind: "buyer", value: person.id).any?
            @found = { at: ms(clock - @started), after: ms(clock - @sent) }
            Risk::Findings.forget! # read it now, not within the second
            return true
          end
          sleep LOOK_EVERY
        end
        @log.call("demo: chase: nobody noticed")
        false
      end

      def usd(cents) = Jwallet::Shared::Money.new(amount_minor: cents, currency: "USD")
      def ms(seconds) = (seconds * 1000).round
      def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
