# frozen_string_literal: true

require_relative "sweeper"

module Jwallet
  module Orchestrator
    module Recovery
      # Card payment attempts (order payments, top-ups and the card leg of a
      # funding plan) that have not ended.
      #
      # - PENDING, UNKNOWN: PaymentWorkflow should be asking Stripe right now.
      # - CAPTURE_REQUESTED, CANCEL_REQUESTED: the merchant asked and Stripe
      #   has not answered; the request is signalled again, with start.
      # - REQUIRES_ACTION, AUTHORIZED, PROCESSING: waiting for the buyer, the merchant or a bank,
      #   for days perhaps, but something must be there to end the wait.
      #
      # It never calls StartCardPayment or creates an attempt, and the workflow
      # looks an old attempt up at Stripe rather than creating a PaymentIntent
      # for it, so recovery can never become a second charge.
      class CardPayments < Sweeper
        activity_name "RecoverCardPayments"

        ATTEMPTS = Sequel[:payments][:payment_attempts]
        SIGNALS = { "CAPTURE_REQUESTED" => ["capture", {}],
                    "CANCEL_REQUESTED" => ["cancel", { "reason" => "requested_by_customer" }] }.freeze
        ACTIVE = (%w[PENDING UNKNOWN] + SIGNALS.keys).freeze
        WAITING = %w[REQUIRES_ACTION AUTHORIZED PROCESSING].freeze
        WAITING_MIN_AGE = 3600

        private

        def unfinished(min_age)
          active = Sequel[status: ACTIVE] & older_than(:updated_at, min_age)
          waiting = Sequel[status: WAITING] & older_than(:updated_at, [min_age, WAITING_MIN_AGE].max)
          db[ATTEMPTS].where(active | waiting)
        end

        def resume(row)
          id = "card-payment-#{row[:id]}"
          signal, payload = SIGNALS[row[:status]]
          return signal_with_start("PaymentWorkflow", input(row), signal, payload, id:) if signal

          start("PaymentWorkflow", input(row), id:)
        end

        # What edge_api's PaymentWorkflows.start sends, plus the PaymentIntent
        # if core has seen it.
        def input(row)
          { "attempt_id" => row[:id], "order_id" => row[:order_id], "amount_minor" => row[:amount],
            "currency" => row[:currency], "capture_method" => row[:capture_method],
            "stripe_payment_method_id" => row[:stripe_payment_method_id],
            "stripe_customer_id" => row[:stripe_customer_id], "created_at" => row[:created_at].utc.iso8601,
            "recurring" => row[:recurring], "payment_type" => ("us_bank_account" if row[:method] == "BANK"),
            "payment_intent_id" => row[:stripe_payment_intent_id], "kind" => workflow_kind(row) }.compact
        end

        # Core's CardAttemptToRun kind: "topup" for top-ups, "capture" for a
        # funding plan's card leg, none for a plain order payment.
        def workflow_kind(row)
          if row[:kind] == "TOPUP" then "topup"
          elsif row[:funding_plan_id] then "capture"
          end
        end
      end
    end
  end
end
