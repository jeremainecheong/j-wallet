# frozen_string_literal: true

require "securerandom"
require "jwallet/ops"

# Specs tagged :db run against a real CockroachDB with migrations applied
# (make up migrate). Fixtures are written as root through ADMIN_DATABASE_URL,
# because ops_reader (OPS_DATABASE_URL) can write nothing; queries run as
# ops_reader, so the specs also prove the role can read what the console needs.
# CI sets both; locally the specs are skipped with a notice when they are unset.
module DbHelpers
  def self.admin = @admin ||= Sequel.connect(ENV.fetch("ADMIN_DATABASE_URL")).tap { |db| db.extension(:pg_json) }
  def self.ops = @ops ||= Jwallet::Ops::ReadDb.connect

  def admin = DbHelpers.admin
  def ops_db = DbHelpers.ops
  def uuid = SecureRandom.uuid

  # Removes only rows that specs wrote, so a local database keeps its data.
  # Ledger rows stay: the ledger is append-only, and spec journals use
  # spec-only accounts and random reference ids.
  def clean!
    disputes = spec_rows(:cases, :disputes, :stripe_dispute_id, "du_opsspec_%")
    %i[dispute_events dispute_movements].each { |t| admin[Sequel[:cases][t]].where(dispute_id: disputes).delete }
    admin[Sequel[:cases][:disputes]].where(id: disputes).delete
    runs = spec_rows(:recon, :runs, :idempotency_key, "ops-spec-%")
    admin[Sequel[:recon][:exceptions]].where(run_id: runs).delete
    admin[Sequel[:recon][:runs]].where(id: runs).delete
  end

  def spec_rows(schema, table, column, pattern)
    admin[Sequel[schema][table]].where(Sequel.like(column, pattern)).select(:id)
  end

  # cases.disputes.merchant_id references onboarding.merchants, so a
  # merchant id given here gets a merchant row first.
  def dispute(**attrs)
    if attrs[:merchant_id]
      admin[Sequel[:onboarding][:merchants]].insert_conflict.insert(id: attrs[:merchant_id], name: "Ops spec merchant")
    end
    admin[Sequel[:cases][:disputes]].insert_select(
      { stripe_dispute_id: "du_opsspec_#{uuid[0, 12]}", stripe_charge_id: "ch_opsspec_#{uuid[0, 12]}", amount: 5_000,
        currency: "USD", reason: "fraudulent", status: "NEEDS_RESPONSE" }.merge(attrs)
    )
  end

  def recon_run(**attrs)
    admin[Sequel[:recon][:runs]].insert_select(
      { run_type: "stripe_match", idempotency_key: "ops-spec-#{uuid}", status: "DONE" }.merge(attrs)
    )
  end

  def recon_exception(run_id:, **attrs)
    admin[Sequel[:recon][:exceptions]].insert_select(
      { run_id:, kind: "missing_internal", reference: "capture:pi_#{uuid[0, 8]}", source: "capture",
        amount_minor: 1_000, currency: "USD" }.merge(attrs)
    )
  end

  def ledger_account(owner_type: "platform", purpose: "ops_spec_#{uuid[0, 8]}", currency: "USD")
    admin[Sequel[:ledger][:ledger_accounts]].insert_select(owner_type:, owner_id: owner_type == "platform" ? nil : uuid,
                                                           purpose:, currency:)[:id]
  end

  # Writes a journal directly, bypassing core: specs only, to have something
  # to look up. entries: [[ledger_account_id, signed_amount], ...]
  def journal(reference_type:, reference_id:, entries:, kind: "spec", currency: "USD", reverses: nil, at: Time.now)
    id = admin[Sequel[:ledger][:journals]].insert_select(kind:, reference_type:, reference_id:,
                                                         reverses_journal_id: reverses, created_at: at)[:id]
    entries.each do |account_id, amount|
      admin[Sequel[:ledger][:postings]].insert(journal_id: id, ledger_account_id: account_id, amount:, currency:)
    end
    id
  end
end

RSpec.configure do |config|
  config.include DbHelpers, :db
  config.before(:each, :db) do
    if ENV["ADMIN_DATABASE_URL"].to_s.empty? || ENV["OPS_DATABASE_URL"].to_s.empty?
      skip "ADMIN_DATABASE_URL and OPS_DATABASE_URL are not set; run make up migrate and export them"
    end
    clean!
  end
  config.after(:each, :db) { clean! unless ENV["ADMIN_DATABASE_URL"].to_s.empty? }
  config.disable_monkey_patching!
  config.order = :random
end
