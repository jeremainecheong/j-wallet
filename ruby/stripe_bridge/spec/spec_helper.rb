# frozen_string_literal: true

ENV["STRIPE_SECRET_KEY"] ||= "sk_test_unit"

require "json"
require "securerandom"
require "stripe"
require_relative "../lib/jwallet/stripe_bridge"
require_relative "../lib/jwallet/stripe_bridge/webhook_app"

module StripeSpecHelpers
  # A Stripe error as the gem raises it from an HTTP error response.
  def stripe_error(klass, status, error, message: "stripe said no")
    args = [Stripe::CardError, Stripe::InvalidRequestError].include?(klass) ? [message, nil] : [message]
    klass.new(*args, http_status: status, json_body: { error: }, code: error[:code])
  end

  def payment_intent(id: "pi_1", status: "succeeded", **extra)
    Stripe::PaymentIntent.construct_from({ id:, object: "payment_intent", status:, amount: 1000, currency: "usd" }.merge(extra))
  end
end

RSpec.configure do |config|
  config.include StripeSpecHelpers
  config.disable_monkey_patching!
  config.order = :random
  # Database specs need CockroachDB with migrations applied; CI provides it.
  config.filter_run_excluding(:db) unless ENV["DATABASE_URL"]
  # Contract specs run the activities against python/packages/stripe_fake.
  config.filter_run_excluding(:stripe_fake) unless ENV["STRIPE_FAKE_URL"]
end
