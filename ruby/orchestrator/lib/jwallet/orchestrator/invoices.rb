# frozen_string_literal: true

require "temporalio/activity"
require "temporalio/workflow"
require "jwallet_proto"
require "jwallet/core_stub"

module Jwallet
  module Orchestrator
    # The emails that remind a shop's customers of an invoice. Core decides
    # which are due and queues them; this only asks it to, all day long,
    # because it is nine in the morning somewhere every hour.
    module Invoices
      class SendReminders < Temporalio::Activity::Definition
        activity_name "SendInvoiceReminders"

        # Core looks at this many in one call. A full page means more are due.
        PAGE = 200
        MAX_PAGES = 50

        def initialize(stub: nil)
          super()
          @stub = stub
        end

        def execute(_input = nil)
          looked_at = 0
          MAX_PAGES.times do
            count = stub.run_invoice_reminders(Jwallet::Core::V1::RunInvoiceRemindersRequest.new).count
            looked_at += count
            break if count < PAGE
          end
          { "looked_at" => looked_at }
        end

        private

        def stub
          @stub ||= Jwallet::CoreStub.build(Jwallet::Core::V1::InvoicesService, ENV.fetch("CORE_GRPC_ADDRESS", "localhost:50051"),
                                            caller: "orchestrator")
        end
      end

      ACTIVITIES = [SendReminders].freeze

      class RemindersWorkflow < Temporalio::Workflow::Definition
        workflow_name "InvoiceReminders"

        def execute(_input = nil)
          retry_policy = Temporalio::RetryPolicy.new(max_attempts: 3)
          Temporalio::Workflow.execute_activity("SendInvoiceReminders", {}, start_to_close_timeout: 300, retry_policy:)
        end
      end

      WORKFLOWS = [RemindersWorkflow].freeze
    end
  end
end
