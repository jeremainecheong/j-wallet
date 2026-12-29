# frozen_string_literal: true

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
ENV["MAIL_SECRETS_KEY"] ||= "spec-only-not-a-secret-0123456789abcdef"
require "securerandom"
require "webmock/rspec"
require "jwallet/mailer"
require "jwallet/mailer/notifications"
require "jwallet/mailer/samples"
require "jwallet/mailer/sender"

Jwallet::Mailer.logger = Logger.new(File::NULL)

# Specs tagged :db run against a real CockroachDB with migrations applied
# (make up migrate), as the mailer role in DATABASE_URL. Fixtures are written
# through ADMIN_DATABASE_URL (root), which also empties the queue before each
# example, because senders claim whatever is due.
module DbHelpers
  def db = Jwallet::Mailer.db

  def admin_db = @admin_db ||= Sequel.connect(ENV.fetch("ADMIN_DATABASE_URL"))

  def queue = db[Jwallet::Mailer::Queue::TABLE]

  def enqueue(template: "welcome", to: "ana@example.com", dedupe_key: SecureRandom.uuid, **)
    Jwallet::Shared::Db.transaction(db) { Jwallet::Mailer.enqueue(db, template:, to:, dedupe_key:, **) }
  end

  def make_due(id) = queue.where(id:).update(next_attempt_at: Sequel.lit("now() - INTERVAL '1 second'"))

  def config(**overrides) = Jwallet::Mailer::Config.from_env({}).with(max_per_second: 10_000.0, **overrides)
end

RSpec.configure do |config|
  config.include DbHelpers, :db
  config.before(:each, :db) do
    if ENV["DATABASE_URL"].to_s.empty? || ENV["ADMIN_DATABASE_URL"].to_s.empty?
      skip "DATABASE_URL and ADMIN_DATABASE_URL are not set; run make up migrate and export them"
    end
    tables = %w[emails email_preferences demo_inbox push_subscriptions push_preferences]
    tables.each { admin_db.run("DELETE FROM integration.#{it} WHERE true") }
  end
  config.disable_monkey_patching!
  config.order = :random
end
