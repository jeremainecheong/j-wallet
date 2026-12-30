# frozen_string_literal: true

require_relative "lib/jwallet/demo"

Jwallet::Demo::Guard.check_settings!
Jwallet::Demo::Timeline.install!
Jwallet::Shared::Db.observer = Jwallet::Demo::Burst::Again

$stdout.sync = true
log = ->(message) { puts message }
engine = Jwallet::Demo::Engine.new(
  db: Jwallet::Shared::Db.connect(max_connections: 14),
  admin: Jwallet::Shared::Db.connect(ENV.fetch("ADMIN_DATABASE_URL"), max_connections: 4),
  stripe: Jwallet::Demo::FakeStripe.new, temporal: Jwallet::Demo::Schedules.connect(log:), log:
)
# Build in the background so the web app can show how far along it is.
Thread.new do
  engine.start
rescue StandardError => e
  log.call("demo: #{e.class}: #{e.message}")
  exit!(1)
end

run Jwallet::Demo::App.new(engine)
