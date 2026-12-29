# frozen_string_literal: true

require "jwallet/shared"
require "jwallet/telemetry/database"
require "jwallet/telemetry/rack"
require "jwallet/telemetry/temporal"
require_relative "lib/jwallet/stripe_bridge/webhook_app"

telemetry = Jwallet::Telemetry.setup("stripe-bridge")
telemetry::Database.install!
db = telemetry::Database.watch(Jwallet::Shared::Db.connect)
temporal = telemetry::Temporal.watch(telemetry::Temporal.connect)

use telemetry::Rack, routes: { "/stripe/webhooks" => "/stripe/webhooks" }
run Jwallet::StripeBridge::WebhookApp.new(
  store: Jwallet::StripeBridge::EventStore.new(db),
  dispatcher: Jwallet::StripeBridge::Dispatcher.new(temporal)
)
