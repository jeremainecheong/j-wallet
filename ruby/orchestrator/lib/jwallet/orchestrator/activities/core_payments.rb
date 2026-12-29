# frozen_string_literal: true

require "temporalio/activity"
require_relative "../core_client"

module Jwallet
  module Orchestrator
    module Activities
      # Thin activities over CoreClient. Core's RPCs are idempotent and
      # forward-only, so Temporal may retry them freely.
      class CoreActivity < Temporalio::Activity::Definition
        def initialize(core: CoreClient.new)
          super()
          @core = core
        end

        private

        attr_reader :core

        def args(input, *keys) = keys.to_h { |k| [k, input[k.to_s]] }
      end

      class CoreApplyPaymentIntent < CoreActivity
        activity_name "CoreApplyPaymentIntent"

        # input: attempt_id, payment_intent (Hash), source (api, lookup, webhook)
        def execute(input) = core.apply_payment_intent(**args(input, :attempt_id, :payment_intent, :source))
      end

      class CoreMarkOutcomeUnknown < CoreActivity
        activity_name "CoreMarkOutcomeUnknown"

        def execute(input) = core.mark_outcome_unknown(**args(input, :attempt_id, :reason))
      end

      class CoreFailCardPayment < CoreActivity
        activity_name "CoreFailCardPayment"

        def execute(input) = core.fail_card_payment(**args(input, :attempt_id, :code, :message))
      end

      class CoreGetCardPayment < CoreActivity
        activity_name "CoreGetCardPayment"

        def execute(input) = core.get_card_payment(**args(input, :attempt_id))
      end

      class CoreApplyStripeEvent < CoreActivity
        activity_name "CoreApplyStripeEvent"

        def execute(input) = core.apply_stripe_event(**args(input, :stripe_event_id))
      end

      # Sets integration.stripe_events.applied_at once a StripeEventWorkflow
      # has handled an event, so the bridge's sweeper stops re-dispatching it.
      class MarkStripeEventApplied < Temporalio::Activity::Definition
        activity_name "MarkStripeEventApplied"

        def initialize(db:)
          super()
          @db = db
        end

        def execute(stripe_event_id)
          @db[Sequel[:integration][:stripe_events]]
            .where(stripe_event_id:, applied_at: nil)
            .update(applied_at: Sequel::CURRENT_TIMESTAMP)
          nil
        end
      end
    end
  end
end
