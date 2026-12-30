# frozen_string_literal: true

module Jwallet
  module Demo
    class Burst
      # Looks on while a burst runs: ten times a second it reads all twelve
      # balances at one instant, and somebody else's wallet to hear how others
      # are doing (Pace).
      class Watcher
        EVERY = 0.1
        # The first look waits until the moment it reads lies inside the burst. Sooner, it would see
        # the wallets as they were before the last one was filled or levelled.
        FIRST = 0.15
        # One statement sees one instant. A little in the past, because reading
        # the past never waits for a payment under way, nor makes one wait.
        SNAPSHOT = <<~SQL.strip
          SELECT ledger_account_id, amount
            FROM ledger.balances
              AS OF SYSTEM TIME '-100ms'
           WHERE ledger_account_id IN :accounts
        SQL

        # at: ms into the burst. others: ms that somebody else's read took.
        Sample = Data.define(:at, :balances, :limit, :others)

        attr_reader :samples

        def self.time
          started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          yield
          (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000
        end

        # What reading a wallet takes now, in ms: the middle of five.
        def self.usual(db, bystander) = Array.new(5) { time { Wallet.balance(db, bystander) } }.sort[2]

        def initialize(db, people, pace:, bystander:, clock:)
          @db = db
          @people = people
          @pace = pace
          @bystander = bystander
          @clock = clock
          @samples = []
        end

        def run
          @thread = Thread.new do
            sleep FIRST
            until @done
              look
              sleep EVERY
            end
          end
        end

        def finish
          @done = true
          @thread&.join
        end

        def lowest = samples.flat_map(&:balances).min
        def totals = samples.map { it.balances.sum }

        private

        # A look that fails is left out; the next one follows.
        def look
          others = self.class.time { Wallet.balance(@db, @bystander) }
          @pace.heard(others)
          at = @clock.call
          held = @db.fetch(SNAPSHOT, accounts: @people.account_ids).to_hash(:ledger_account_id, :amount)
          @samples << Sample.new(at:, balances: held.values_at(*@people.account_ids), limit: @pace.limit, others: others.round(1))
        rescue Sequel::Error
          nil
        end
      end
    end
  end
end
