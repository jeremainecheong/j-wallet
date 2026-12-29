# frozen_string_literal: true

ENV["WEBHOOK_SECRET_KEYS"] ||= "local:6c6f63616c2d776562686f6f6b2d6b6579732d6e6f742d612d73656372657431"
$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "securerandom"
require "webmock/rspec"
require "jwallet/webhook_dispatcher"

Jwallet::WebhookDispatcher.logger = Logger.new(File::NULL)

# Specs tagged :db run against a real CockroachDB with migrations applied
# (make up migrate), as the webhook_dispatcher role in DATABASE_URL. Each one
# starts from empty webhook tables, cleared through ADMIN_DATABASE_URL (root),
# because the dispatcher role cannot delete. Both unset: skipped locally.
module DbHelpers
  def db
    Jwallet::WebhookDispatcher.db
  end

  def admin_db
    @admin_db ||= Sequel.connect(ENV.fetch("ADMIN_DATABASE_URL"))
  end

  def clear_webhook_tables
    admin_db.transaction do
      %w[merchant_webhook_attempts merchant_webhook_deliveries merchant_webhook_endpoints].each do |table|
        admin_db.run("DELETE FROM integration.#{table} WHERE true")
      end
    end
  end

  def test_config(**overrides)
    Jwallet::WebhookDispatcher::Config.from_env({}).with(allow_http: true, allow_private_hosts: true, **overrides)
  end

  # A merchant row, as onboarding would create it.
  def new_merchant(id = SecureRandom.uuid)
    admin_db[Sequel[:onboarding][:merchants]].insert_conflict.insert(id:, name: "Shop #{id[0, 8]}")
    id
  end

  def new_endpoint(merchant_id: new_merchant, url: "https://merchant.example/hooks", events: ["*"])
    Jwallet::WebhookDispatcher::Endpoints.create(db, merchant_id:, url:, enabled_events: events, config: test_config)
  end

  # Writes an outbox row as core would, and returns it as the dispatcher sees it.
  def outbox_event(merchant_id:, type: "payment.succeeded", payload: {})
    body = { "merchant_id" => merchant_id, "payment_id" => SecureRandom.uuid }.merge(payload)
    event_id = admin_db[Sequel[:integration][:outbox]].returning(:event_id).insert(
      topic: "jwallet.payments.v1", partition_key: SecureRandom.uuid, event_type: type,
      payload: Sequel.cast(JSON.generate(body), :jsonb)
    ).first.fetch(:event_id)
    Jwallet::WebhookDispatcher::Event.from_row(admin_db[Sequel[:integration][:outbox]].where(event_id:).first)
  end

  def delivery(event_id, endpoint_id)
    db[Jwallet::WebhookDispatcher::Tables::DELIVERIES].where(event_id:, endpoint_id:).first
  end

  def attempts_for(event_id, endpoint_id)
    db[Jwallet::WebhookDispatcher::Tables::ATTEMPTS].where(event_id:, endpoint_id:).order(:attempt).all
  end

  # Makes every pending delivery due now, as if its wait had passed.
  def make_due
    admin_db[Jwallet::WebhookDispatcher::Tables::DELIVERIES].where(status: "PENDING")
                                                            .update(next_attempt_at: Sequel.lit("now() - INTERVAL '1 second'"))
  end

  def wd = Jwallet::WebhookDispatcher

  # The single element of a list, failing the example otherwise.
  def only(items)
    expect(items.size).to eq(1)
    items.first
  end
end

RSpec.configure do |config|
  config.include DbHelpers, :db
  config.before(:each, :db) do
    if ENV["DATABASE_URL"].to_s.empty? || ENV["ADMIN_DATABASE_URL"].to_s.empty?
      skip "DATABASE_URL and ADMIN_DATABASE_URL are not set; run make up migrate and export them"
    end
    clear_webhook_tables
  end
  config.disable_monkey_patching!
  config.order = :random
end
