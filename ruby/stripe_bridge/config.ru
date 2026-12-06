# frozen_string_literal: true

require "jwallet/shared"
require "temporalio/client"
require_relative "lib/jwallet/stripe_bridge/webhook_app"

temporal = Temporalio::Client.connect(ENV.fetch("TEMPORAL_ADDRESS", "localhost:7233"), "default")

run Jwallet::StripeBridge::WebhookApp.new(
  store: Jwallet::StripeBridge::EventStore.new(Jwallet::Shared::Db.connect),
  dispatcher: Jwallet::StripeBridge::Dispatcher.new(temporal)
)
