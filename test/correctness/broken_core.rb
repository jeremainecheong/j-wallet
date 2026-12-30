#!/usr/bin/env ruby
# frozen_string_literal: true

# Core with one well-known mistake put in, to show that `jwallet-loadgen torture` notices it. A checker that has
# never said "wrong" proves little. Never part of any image or of `make up`; run by test/correctness/sabotage.py.
#
#   MISTAKE=key_later CORE_GRPC_PORT=50053 bundle exec ruby ../../test/correctness/broken_core.rb   (in ruby/core)
require "bundler/setup"
$LOAD_PATH.unshift(File.expand_path("../../ruby/core/lib", __dir__))
require "jwallet/core/server"
require "jwallet/telemetry/database"

MISTAKES = {
  # The money moves in one transaction and its key is written down in the next one.
  "key_later" => lambda {
    Idempotency.define_singleton_method(:settle) do |db, actor:, operation:, key:, params:, refusals:, &effect|
      request = { actor:, operation:, key:, params: }
      table = db[Idempotency::TABLE].where(actor:, operation:, idem_key: key)
      if table.empty?
        response = Jwallet::Shared::Db.transaction(db) { effect.call }
        Jwallet::Shared::Db.transaction(db) { run(db, **request, refusals:) { response } }
      else
        Jwallet::Shared::Db.transaction(db) { run(db, **request, refusals:, &effect) }
      end
    rescue *refusals.keys => e
      raise if refuse(db, e, refusals:, **request)

      Jwallet::Shared::Db.transaction(db) { run(db, **request, refusals:, &effect) }
    end
  },
  # "No" is said but not written down, so a late copy of the request may still go through.
  "forgotten_refusal" => -> { Idempotency.define_singleton_method(:refuse) { |*, **| true } },
  # Balances come from a copy of the data that is a second behind.
  "old_balance" => lambda {
    Wallet.define_singleton_method(:balance) do |db, wallet_id|
      row = db.fetch("SELECT b.amount, w.currency FROM wallet.wallets w JOIN ledger.balances b USING (ledger_account_id)
                      AS OF SYSTEM TIME '-1s' WHERE w.id = ?", wallet_id).first
      Jwallet::Shared::Money.new(amount_minor: row[:amount], currency: row[:currency])
    end
  },
  # The balance is read without a lock, and what was read plus the change is written back.
  "lost_update" => lambda {
    Jwallet::Shared::Db.send(:remove_const, :SESSION_SETTINGS)
    Jwallet::Shared::Db.const_set(:SESSION_SETTINGS, ["SET default_transaction_isolation = 'read committed'"])
    Ledger::Poster.prepend(Module.new do
      def lock(ids) = @read = @db[Ledger::BALANCES].where(ledger_account_id: ids).select_hash(:ledger_account_id, :amount)

      def balances_sql(deltas)
        amounts = deltas.to_h { |id, delta| [id, @read.fetch(id) + delta] }
        return if amounts.empty?

        @db[Ledger::BALANCES].where(ledger_account_id: amounts.keys)
                             .update_sql(amount: Sequel.case(amounts.to_a, 0, :ledger_account_id))
      end
      private :lock, :balances_sql
    end)
  }
}.freeze

MISTAKES.fetch(ENV.fetch("MISTAKE")).call
Jwallet::Telemetry.setup("core")
Jwallet::Core::Server.new.start
