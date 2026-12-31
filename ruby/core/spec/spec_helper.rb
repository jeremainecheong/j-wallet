# frozen_string_literal: true

ENV["JWALLET_FIELD_KEYS"] ||= "local:6c6f63616c2d6f6e6c792d6e6f742d612d7365637265742d6b65792d30303031"
ENV["WEBHOOK_SECRET_KEYS"] ||= "local:6c6f63616c2d776562686f6f6b2d6b6579732d6e6f742d612d73656372657431"
ENV["MAIL_SECRETS_KEY"] ||= "spec-only-not-a-secret-0123456789abcdef"
# Specs send money about in ways no honest person would. The ones about fraud
# checks turn them on.
ENV["LEDGER_LOG_KEY"] ||= "6c6f63616c2d6c65646765722d6c6f672d6b65792d6e6f742d7365637265742d"
ENV["RISK_MODE"] ||= "observe"
# An event that does not fit its schema fails the spec that made it.
ENV["EVENT_SHAPES"] ||= "strict"
require "securerandom"
require "jwallet/core"

# A check that fails falls back quietly by design. In specs that would hide a
# mistake, so it is said out loud.
Risk.observer = Object.new.extend(Risk::Listening).tap do |observer|
  observer.define_singleton_method(:failed) { |error| warn("fraud check fell back: #{error.class}: #{error.message}") }
end

# Specs tagged :db run against a real CockroachDB with migrations and seeds
# applied (make up migrate seed), as the ruby_core role in DATABASE_URL. CI
# always sets it; locally they are skipped with a notice when it is unset.
module DbHelpers
  def db = Jwallet::Core.db

  def usd(amount_minor) = Jwallet::Shared::Money.new(amount_minor:, currency: "USD")

  # Buyers must verify before they may send money or hold much, so by
  # default the owner is a verified buyer (a sandbox check, no Stripe).
  def verify_buyer(buyer_id) = Identity.verify_for_test(db, actor: "spec", key: SecureRandom.uuid, buyer_id:)

  def new_wallet(balance: 0, currency: "USD", verified: true, owner_id: SecureRandom.uuid)
    verify_buyer(owner_id) if verified
    wallet_id = Wallet.open(db, owner_id:, currency:)
    if balance.positive?
      Wallet.fund_for_test(db, actor: "spec", key: SecureRandom.uuid, wallet_id:,
                               amount: Jwallet::Shared::Money.new(amount_minor: balance, currency:))
    end
    wallet_id
  end

  # Merchants must finish Stripe onboarding before they take payments, so by
  # default the merchant gets a synthetic verified account.
  def new_merchant(fee_bps: 0, verified: true)
    merchant_id = Merchants.create(db, actor: "spec", key: SecureRandom.uuid, name: "Spec Shop", fee_bps:).fetch("merchant_id")
    Onboarding.verify_for_test(db, actor: "spec", key: SecureRandom.uuid, merchant_id:) if verified
    merchant_id
  end

  def new_order(merchant_id, amount, intent: "CAPTURE", currency: "USD")
    Orders.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id:, intent:,
                      amount: Jwallet::Shared::Money.new(amount_minor: amount, currency:)).fetch("id")
  end

  def platform_balance(purpose) = Ledger.balance(db, Ledger.platform_account(db, purpose, "USD"))

  # Runs the block in n threads released at the same moment; returns each
  # thread's value or the exception it raised.
  def race(threads)
    gate = Queue.new
    workers = Array.new(threads) do |i|
      Thread.new do
        gate.pop
        yield i
      rescue StandardError => e
        e
      end
    end
    threads.times { gate << :go }
    workers.map(&:value)
  end

  def owner_of(wallet_id) = Wallet.find!(db, wallet_id)[:owner_id]

  def balance_of(wallet_id) = Wallet.balance(db, wallet_id).amount_minor

  # Every switch as the catalogue has it. For specs that change one, afterwards.
  def reset_features
    [Features::SHOPS, Features::SWITCHES, Features::STAMP].each { db[it].delete }
    Features::Watch.forget
    Features::Live.refresh
  end

  def switch_feature(key, action, **)
    Features::Desk.new(db, Features::Desk::AUTOMATIC).change(key, action, version: nil, note: "",
                                                                          merchant_id: nil, percentage: nil, **)
  end

  # Sum of each journal's postings; a balanced ledger returns all zeros.
  def journal_sums(journal_ids)
    db[Ledger::POSTINGS].where(journal_id: journal_ids).group(:journal_id).select_map(Sequel.function(:sum, :amount))
  end
end

require_relative "support/clickhouse_helpers"

RSpec.configure do |config|
  config.include DbHelpers, :db
  config.include ClickhouseHelpers, :db
  config.before(:each, :db) do
    skip "DATABASE_URL is not set; run make up migrate seed and export it" if ENV["DATABASE_URL"].to_s.empty?
  end
  config.disable_monkey_patching!
  config.order = :random
end
