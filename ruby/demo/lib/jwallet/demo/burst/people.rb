# frozen_string_literal: true

require "securerandom"

module Jwallet
  module Demo
    class Burst
      # The twelve people a burst moves money between, kept apart from the rest
      # of the cast so that no visitor finds their balance changed by it.
      #
      # OPENING goes into each wallet once, when the world opens. After that
      # nothing enters or leaves the circle, so however many payments visitors
      # fire, the twelve wallets together must hold exactly TOTAL.
      class People
        Person = Data.define(:name, :owner_id, :wallet_id, :account_id)
        NAMES = ["Amara Voss", "Bruno Tamm", "Celeste Oduya", "Dario Finch", "Esme Larkin", "Farid Noor", "Greta Solberg",
                 "Hiro Castell", "Isla Renner", "Jonas Wilde", "Kiri Matai", "Lior Penn"].freeze
        OPENING = 100_00
        TOTAL = OPENING * NAMES.size
        CURRENCY = "USD"
        ACTOR = "demo:burst"

        def self.open(db)
          new(db, NAMES.each_with_index.map { |name, i| join(db, name, i) })
        end

        # Safe to repeat: after a restart it finds the same twelve and adds no money.
        def self.join(db, name, index)
          owner_id = format("b0b0b0b0-0000-4000-8000-%012d", index + 1)
          first_name, last_name = name.split
          same = { actor: ACTOR, key: "join-#{index}" }
          wallet_id = Wallet.open(db, owner_id:, currency: CURRENCY)
          Identity.submit_profile(db, **same, buyer_id: owner_id, first_name:, last_name:, country: "US")
          Identity.verify_for_test(db, **same, buyer_id: owner_id)
          Wallet.fund_for_test(db, **same, wallet_id:, amount: People.usd(OPENING))
          Person.new(name:, owner_id:, wallet_id:, account_id: Wallet.find!(db, wallet_id)[:ledger_account_id])
        end
        private_class_method :join

        def self.usd(cents) = Jwallet::Shared::Money.new(amount_minor: cents, currency: CURRENCY)

        attr_reader :all

        def initialize(db, all)
          @db = db
          @all = all
        end

        def names = all.map(&:name)
        def wallet_ids = all.map(&:wallet_id)
        def account_ids = all.map(&:account_id)

        # What each holds now, in the order of all.
        def balances = Ledger.balances(@db, account_ids).values_at(*account_ids)

        # Whoever has more than OPENING pays whoever has less, so the next
        # burst starts level. Real payments, like the rest.
        def settle_up
          self.class.settling(balances).each do |from, to, amount|
            pay(@db, from, to, amount, key: "settle-#{SecureRandom.uuid}")
          end
        end

        # [[from, to, amount], ...] that brings every balance to its share, in at most size - 1 payments.
        def self.settling(balances, level: OPENING)
          over, under = balances.map.with_index { |held, i| [i, held - level] }.reject { |_, off| off.zero? }
                                .partition { |_, off| off.positive? }
          payments = []
          until over.empty? || under.empty?
            amount = [over.first[1], -under.first[1]].min
            payments << [over.first[0], under.first[0], amount]
            over.first[1] -= amount
            under.first[1] += amount
            [over, under].each { |side| side.shift if side.first[1].zero? }
          end
          payments
        end

        def pay(db, from, to, amount, key:)
          Wallet.transfer(db, actor: ACTOR, key:, from_wallet_id: all[from].wallet_id, to_wallet_id: all[to].wallet_id,
                              amount: self.class.usd(amount))
        end
      end
    end
  end
end
