# frozen_string_literal: true

require "temporalio/error"
require "temporalio/workflow"

module Jwallet
  module Orchestrator
    module Workflows
      class Payment < Temporalio::Workflow::Definition
        # How the workflow asks Stripe. Workflow context only.
        module StripeCalls
          private

          def declined?(payment_intent)
            payment_intent["status"] == "requires_payment_method" && payment_intent["last_payment_error"]
          end

          # Stripe lets a declined PaymentIntent be paid again, for example from a
          # page still open in the buyer's browser. It is canceled before core
          # reopens the order, so only one payment can ever take the money. If
          # Stripe refuses, it was paid or canceled meanwhile: take what it is now.
          def close_declined(payment_intent)
            closed = begin
              stripe("StripeCancelPaymentIntent",
                     { "attempt_id" => @attempt_id, "payment_intent_id" => payment_intent["id"], "reason" => "abandoned" })
            rescue Temporalio::Error::ActivityError => e
              raise unless failure_type(e) == "StripeInvalidRequest"

              stripe("StripeRetrievePaymentIntent", "payment_intent_id" => payment_intent["id"])
            end
            # Stripe may drop the reason for the decline when it cancels.
            return closed unless closed["status"] == "canceled"

            closed.merge("last_payment_error" => payment_intent["last_payment_error"])
          end

          # Only the create gives up on an outage (the attempt is then UNKNOWN,
          # which core and the buyer should know). The rest have no other move
          # than to keep asking.
          def stripe(activity, input)
            Temporalio::Workflow.execute_activity(
              activity, input,
              task_queue: STRIPE_TASK_QUEUE, start_to_close_timeout: 30,
              schedule_to_close_timeout: activity == "StripeCreatePaymentIntent" ? CREATE_PATIENCE : nil,
              retry_policy: STRIPE_RETRY
            )
          end

          # The ApplicationError type behind an activity failure, if any (nil for
          # a timeout).
          def failure_type(error)
            error.cause.is_a?(Temporalio::Error::ApplicationError) ? error.cause.type : nil
          end
        end
      end
    end
  end
end
