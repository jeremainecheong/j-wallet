# frozen_string_literal: true

require "json"
require "jwallet/telemetry"
require "stripe"
require "temporalio/activity"
require "temporalio/error"

module Jwallet
  module StripeBridge
    module Activities
      # Base class for every Stripe activity.
      #
      # Subclasses call stripe_call with the Stripe idempotency key for the
      # operation. Stripe errors become Temporal ApplicationErrors with a stable
      # type, so workflows can tell "try again" from "Stripe said no":
      #
      #   StripeTransient          retryable: network, 429, 5xx, lock_timeout
      #   StripeCardError          non-retryable; details[0] is Stripe's error
      #   StripeInvalidRequest     non-retryable
      #   StripeIdempotencyMismatch non-retryable: same key, different params
      #   StripeAuthentication     non-retryable
      #   StripePermission         non-retryable
      class Base < Temporalio::Activity::Definition
        NON_RETRYABLE_TYPES = %w[
          StripeCardError StripeInvalidRequest StripeIdempotencyMismatch StripeAuthentication StripePermission
        ].freeze

        # Stripe answers these with 4xx, but they clear on their own.
        TRANSIENT_CODES = %w[lock_timeout idempotency_key_in_use rate_limit].freeze

        def initialize(client: StripeBridge.client)
          super()
          @client = client
        end

        # Plain JSON (string keys) for any Stripe object or Hash, so results
        # survive Temporal's JSON payload converter unchanged.
        def self.plain(obj)
          return nil if obj.nil?

          JSON.parse(JSON.generate(obj.respond_to?(:to_hash) ? obj.to_hash : obj))
        end

        private

        attr_reader :client

        def stripe_call(idempotency_key: nil, stripe_account: nil)
          observed { yield client, { idempotency_key:, stripe_account: }.compact }
        rescue Stripe::StripeError => e
          raise translate(e)
        end

        # A span and a metric per request, named after the activity.
        def observed
          operation = self.class.name.to_s.split("::").last.to_s
          started = Jwallet::Telemetry::Metrics.now
          outcome = "ok"
          Jwallet::Telemetry::Tracing.in_span("stripe #{operation}", kind: :client) do |span|
            yield
          rescue Stripe::StripeError => e
            outcome = telemetry_outcome(e)
            # Stripe support asks for the request id first.
            span.add_attributes({ "stripe.request_id" => e.request_id, "stripe.error_code" => e.code }.compact)
            raise
          end
        ensure
          Jwallet::Telemetry::Metrics::STRIPE.observe(Jwallet::Telemetry::Metrics.now - started, labels: { operation:, outcome: })
        end

        def telemetry_outcome(error)
          return "declined" if error.is_a?(Stripe::CardError)

          translate(error).type == "StripeTransient" ? "transient" : "refused"
        end

        def translate(error)
          case error
          when Stripe::CardError then failure("StripeCardError", error, non_retryable: true)
          when Stripe::IdempotencyError then failure("StripeIdempotencyMismatch", error, non_retryable: true)
          when Stripe::AuthenticationError then failure("StripeAuthentication", error, non_retryable: true)
          when Stripe::PermissionError then failure("StripePermission", error, non_retryable: true)
          when Stripe::InvalidRequestError
            transient = TRANSIENT_CODES.include?(error.code) || error.http_status == 409
            failure(transient ? "StripeTransient" : "StripeInvalidRequest", error, non_retryable: !transient)
          else
            # APIConnectionError, RateLimitError, APIError (5xx) and anything new.
            failure("StripeTransient", error, non_retryable: false)
          end
        end

        def failure(type, error, non_retryable:)
          details = self.class.plain(error.json_body&.fetch(:error, nil) || {})
          Temporalio::Error::ApplicationError.new(error.message.to_s, details, type:, non_retryable:)
        end

        def fetch(input, key) = input.fetch(key.to_s) { input.fetch(key.to_sym) }

        def optional(input, key) = input[key.to_s] || input[key.to_sym]
      end
    end
  end
end
