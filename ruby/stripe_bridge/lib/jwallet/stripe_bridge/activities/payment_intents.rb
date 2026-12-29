# frozen_string_literal: true

require_relative "base"

module Jwallet
  module StripeBridge
    module Activities
      # PaymentIntent activities for PaymentWorkflow. Each returns the
      # PaymentIntent as a plain Hash (string keys), which core applies with
      # CardPaymentsService.ApplyPaymentIntent.
      #
      # Idempotency keys are derived from the payment attempt id, which core
      # commits before the workflow starts, so a retry after a lost response
      # returns the same PaymentIntent instead of charging twice.
      class CreatePaymentIntent < Base
        activity_name "StripeCreatePaymentIntent"

        # Banks approve later payments far more often when the first one said
        # they would come, and must be told when the buyer is not there: then
        # they answer yes or no, and never ask for a confirmation nobody sees.
        RECURRING = { "SETUP" => { setup_future_usage: "off_session" }, "RENEWAL" => { off_session: true } }.freeze

        # input: attempt_id, order_id (nil for top-ups), kind, amount_minor,
        # currency, capture_method, stripe_payment_method_id,
        # stripe_customer_id (optional), payment_type (optional: card, or
        # us_bank_account, whose mandate was given when it was linked),
        # recurring (optional: SETUP or RENEWAL)
        def execute(input)
          attempt_id = fetch(input, :attempt_id)
          params = {
            amount: Integer(fetch(input, :amount_minor)),
            currency: fetch(input, :currency).downcase,
            capture_method: optional(input, :capture_method) || "automatic",
            payment_method: fetch(input, :stripe_payment_method_id),
            payment_method_types: [optional(input, :payment_type) || "card"],
            confirm: true,
            customer: optional(input, :stripe_customer_id),
            metadata: {
              jwallet_attempt_id: attempt_id,
              jwallet_order_id: optional(input, :order_id),
              jwallet_kind: optional(input, :kind) || "capture"
            }.compact,
            **RECURRING.fetch(optional(input, :recurring), {})
          }.compact

          stripe_call(idempotency_key: "#{attempt_id}:create") do |client, opts|
            Base.plain(client.v1.payment_intents.create(params, opts))
          rescue Stripe::CardError => e
            # A decline is an answer, not a failure: Stripe's 402 carries the
            # PaymentIntent (requires_payment_method, last_payment_error set).
            declined = e.json_body&.dig(:error, :payment_intent)
            raise unless declined

            Base.plain(declined)
          end
        end
      end

      class RetrievePaymentIntent < Base
        activity_name "StripeRetrievePaymentIntent"

        def execute(input)
          id = fetch(input, :payment_intent_id)
          stripe_call { |client, opts| Base.plain(client.v1.payment_intents.retrieve(id, {}, opts)) }
        end
      end

      # Finds the PaymentIntent for an attempt by metadata, for when the
      # create outcome is unknown and its id was never seen. Returns nil when
      # Stripe has none. Search is eventually consistent (about a minute), so
      # a nil shortly after a create proves nothing on its own.
      class FindPaymentIntent < Base
        activity_name "StripeFindPaymentIntent"

        def execute(input)
          attempt_id = fetch(input, :attempt_id).to_s
          raise ArgumentError, "bad attempt id" unless attempt_id.match?(/\A[0-9A-Za-z_-]+\z/)

          stripe_call do |client, opts|
            result = client.v1.payment_intents.search({ query: "metadata['jwallet_attempt_id']:'#{attempt_id}'" }, opts)
            Base.plain(result.data.first)
          end
        end
      end

      class CapturePaymentIntent < Base
        activity_name "StripeCapturePaymentIntent"

        # input: attempt_id, payment_intent_id, amount_minor (optional, partial)
        def execute(input)
          id = fetch(input, :payment_intent_id)
          amount = optional(input, :amount_minor)
          params = amount ? { amount_to_capture: Integer(amount) } : {}
          stripe_call(idempotency_key: "#{fetch(input, :attempt_id)}:capture") do |client, opts|
            Base.plain(client.v1.payment_intents.capture(id, params, opts))
          end
        end
      end

      class CancelPaymentIntent < Base
        activity_name "StripeCancelPaymentIntent"

        # input: attempt_id, payment_intent_id, reason (optional: abandoned,
        # duplicate, fraudulent, requested_by_customer)
        def execute(input)
          id = fetch(input, :payment_intent_id)
          params = { cancellation_reason: optional(input, :reason) }.compact
          stripe_call(idempotency_key: "#{fetch(input, :attempt_id)}:cancel") do |client, opts|
            Base.plain(client.v1.payment_intents.cancel(id, params, opts))
          end
        end
      end
    end
  end
end
