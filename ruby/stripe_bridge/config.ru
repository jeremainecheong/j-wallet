# frozen_string_literal: true

require "jwallet/shared"
require_relative "lib/jwallet/stripe_bridge/webhook_app"

run Jwallet::StripeBridge::WebhookApp.new(
  store: Jwallet::StripeBridge::EventStore.new(Jwallet::Shared::Db.connect)
)
