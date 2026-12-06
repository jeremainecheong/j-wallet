# frozen_string_literal: true

require "temporalio/activity"
require "temporalio/client"
require_relative "../../orchestrator"
require_relative "../disputes_client"

module Jwallet
  module Orchestrator
    module Activities
      # Thin activities over DisputesClient. Core's dispute RPCs are
      # idempotent (Stripe events apply once, money effects once per kind), so
      # Temporal may retry them freely.
      class DisputeActivity < Temporalio::Activity::Definition
        def initialize(disputes: DisputesClient.new)
          super()
          @disputes = disputes
        end

        private

        attr_reader :disputes

        def args(input, *keys) = keys.to_h { |k| [k, input[k.to_s]] }
      end

      class CoreApplyStripeDispute < DisputeActivity
        activity_name "CoreApplyStripeDispute"

        # input: dispute (Stripe's object), stripe_event_id (optional)
        def execute(input) = disputes.apply_stripe_dispute(**args(input, :dispute, :stripe_event_id))
      end

      class CoreGetDispute < DisputeActivity
        activity_name "CoreGetDispute"

        def execute(input) = disputes.get_dispute(**args(input, :dispute_id, :stripe_dispute_id))
      end

      class CoreRecordDisputeSubmission < DisputeActivity
        activity_name "CoreRecordDisputeSubmission"

        def execute(input) = disputes.record_submission(**args(input, :dispute_id, :actor, :dispute))
      end

      class CoreRecordDisputeAcceptance < DisputeActivity
        activity_name "CoreRecordDisputeAcceptance"

        def execute(input) = disputes.record_acceptance(**args(input, :dispute_id, :actor, :reason, :dispute))
      end

      class CoreAddDisputeNote < DisputeActivity
        activity_name "CoreAddDisputeNote"

        def execute(input) = disputes.add_note(**args(input, :dispute_id, :kind, :actor, :detail))
      end

      # Signals the case's DisputeWorkflow with a Stripe event, starting it
      # first if it is not running. Workflow code cannot signal-with-start,
      # so the event router does it through this activity.
      class SignalDisputeWorkflow < Temporalio::Activity::Definition
        activity_name "SignalDisputeWorkflow"

        def initialize(client: nil)
          super()
          @client = client
        end

        # input: dispute_id, stripe_dispute_id, event {stripe_event_id, type}
        def execute(input)
          workflow_id = "dispute-#{input.fetch('stripe_dispute_id')}"
          start = Temporalio::Client::WithStartWorkflowOperation.new(
            "DisputeWorkflow", input.slice("dispute_id", "stripe_dispute_id"),
            id: workflow_id, task_queue: TASK_QUEUE
          )
          client.signal_with_start_workflow("stripe_event", input.fetch("event"), start_workflow_operation: start)
          workflow_id
        end

        private

        def client = @client || Orchestrator.temporal_client
      end
    end
  end
end
