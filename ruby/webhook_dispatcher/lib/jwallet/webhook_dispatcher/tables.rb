# frozen_string_literal: true

module Jwallet
  module WebhookDispatcher
    module Tables
      ENDPOINTS = Sequel[:integration][:merchant_webhook_endpoints]
      DELIVERIES = Sequel[:integration][:merchant_webhook_deliveries]
      ATTEMPTS = Sequel[:integration][:merchant_webhook_attempts]
      OUTBOX = Sequel[:integration][:outbox]
    end
  end
end
