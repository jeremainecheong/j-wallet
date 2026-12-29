# frozen_string_literal: true

require "grpc"
require "jwallet_proto"
require "temporalio/activity"
require "temporalio/error"
require "temporalio/retry_policy"
require "temporalio/workflow"
require_relative "../orchestrator"

module Jwallet
  module Orchestrator
    # Hourly: core deletes the accounts whose time has come and removes data
    # that is too old; then the same people are deleted at Stripe.
    module PersonalData
      V1 = Jwallet::Core::V1

      class << self
        attr_writer :stub

        def stub
          @stub ||= Jwallet::CoreStub.build(V1::PersonalDataService, ENV.fetch("CORE_GRPC_ADDRESS", "localhost:50051"),
                                            caller: "orchestrator")
        end
      end

      # Returns {customers: [{deletion_id, stripe_customer_id}], failed}.
      class Sweep < Temporalio::Activity::Definition
        activity_name "CoreSweepPersonalData"

        def execute
          swept = PersonalData.stub.sweep_personal_data(V1::SweepPersonalDataRequest.new, deadline: Time.now + 240)
          { "customers" => swept.customers.map { it.to_h.transform_keys(&:to_s) }, "failed" => swept.failed }
        end
      end

      # Input: deletion_id.
      class RecordDeletedAtStripe < Temporalio::Activity::Definition
        activity_name "CoreRecordDeletedAtStripe"

        def execute(deletion_id)
          PersonalData.stub.record_deleted_at_stripe(V1::RecordDeletedAtStripeRequest.new(deletion_id:), deadline: Time.now + 10)
          nil
        end
      end

      # Whatever is not done now is found again an hour later, so nothing
      # here is tried for long.
      class SweepWorkflow < Temporalio::Workflow::Definition
        workflow_name "PersonalDataSweep"

        RETRY = Temporalio::RetryPolicy.new(max_attempts: 3)

        def execute
          swept = Temporalio::Workflow.execute_activity(Sweep, start_to_close_timeout: 250, retry_policy: RETRY)
          swept["customers"].each { delete_at_stripe(it) }
          return swept if swept["failed"].zero?

          raise Temporalio::Error::ApplicationError.new("#{swept['failed']} accounts could not be deleted",
                                                        type: "DeletionFailed")
        end

        private

        def delete_at_stripe(customer)
          Temporalio::Workflow.execute_activity("StripeDeleteCustomer", { "customer_id" => customer["stripe_customer_id"] },
                                                task_queue: STRIPE_TASK_QUEUE, start_to_close_timeout: 30, retry_policy: RETRY)
          Temporalio::Workflow.execute_activity(RecordDeletedAtStripe, customer["deletion_id"], start_to_close_timeout: 15,
                                                                                                retry_policy: RETRY)
        end
      end

      WORKFLOWS = [SweepWorkflow].freeze
      ACTIVITIES = [Sweep, RecordDeletedAtStripe].freeze
    end
  end
end
