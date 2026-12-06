# frozen_string_literal: true

require "securerandom"
require "jwallet/core"

# Specs tagged :db run against a real CockroachDB with migrations and seeds
# applied (make up migrate seed), as the ruby_core role in DATABASE_URL. CI
# always sets it; locally they are skipped with a notice when it is unset.
module DbHelpers
  def db = Jwallet::Core.db

  def usd(amount_minor) = Jwallet::Shared::Money.new(amount_minor:, currency: "USD")

  def new_wallet(balance: 0, currency: "USD")
    wallet_id = Wallet.open(db, owner_id: SecureRandom.uuid, currency:)
    if balance.positive?
      Wallet.fund_for_test(db, actor: "spec", key: SecureRandom.uuid, wallet_id:,
                               amount: Jwallet::Shared::Money.new(amount_minor: balance, currency:))
    end
    wallet_id
  end

  def balance_of(wallet_id) = Wallet.balance(db, wallet_id).amount_minor

  # Sum of each journal's postings; a balanced ledger returns all zeros.
  def journal_sums(journal_ids)
    db[Ledger::POSTINGS].where(journal_id: journal_ids).group(:journal_id).select_map(Sequel.function(:sum, :amount))
  end
end

RSpec.configure do |config|
  config.include DbHelpers, :db
  config.before(:each, :db) do
    skip "DATABASE_URL is not set; run make up migrate seed and export it" if ENV["DATABASE_URL"].to_s.empty?
  end
  config.disable_monkey_patching!
  config.order = :random
end
