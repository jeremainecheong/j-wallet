# frozen_string_literal: true

require "temporalio/client"
require "timeout"

# Starts the billing workflows (ruby/orchestrator/billing.rb), which make the
# Stripe calls for a merchant's plan, and waits for their answer. Workflow
# names are strings so edge_api does not load orchestrator code.
module BillingWorkflows
  TASK_QUEUE = "jwallet-core"
  WAIT_SECONDS = 25

  # Stripe has not answered yet. The change may still go through.
  class StillWorking < StandardError; end
  # Another change of the same account's plan is running.
  class Busy < StandardError; end

  # The change was refused. type is the workflow's error type; message is safe
  # to show.
  class Refused < StandardError
    attr_reader :type

    def initialize(type, message)
      super(message)
      @type = type
    end
  end

  module_function

  # {"status" => "redirect", "url"}, {"status" => "changed"} or
  # {"status" => "unchanged"}.
  def change_plan(account_id:, plan:, return_url:)
    run("BillingChangePlan", { "account_id" => account_id, "plan_code" => plan, "return_url" => return_url },
        id: "billing-change-#{account_id}")
  rescue Temporalio::Error::WorkflowAlreadyStartedError
    raise Busy, "Your plan is already being changed. Try again in a moment."
  end

  # The url, or nil when the account has never paid.
  def portal(account_id:, return_url:)
    run("BillingOpenPortal", { "account_id" => account_id, "return_url" => return_url },
        id: "billing-portal-#{SecureRandom.uuid}")
  end

  # Reads the subscription from Stripe again; joins a sync already running.
  def sync(account_id)
    run("BillingSync", account_id, id: "billing-sync-#{account_id}",
                                   id_conflict_policy: Temporalio::WorkflowIDConflictPolicy::USE_EXISTING)
  end

  def run(workflow, input, **)
    handle = PaymentWorkflows.client.start_workflow(workflow, input, task_queue: TASK_QUEUE, **)
    Timeout.timeout(WAIT_SECONDS) { handle.result }
  rescue Timeout::Error
    raise StillWorking, "This is taking longer than usual. Check back in a minute."
  rescue Temporalio::Error::WorkflowFailedError => e
    raise refusal(e) || e
  end

  def refusal(error)
    cause = error.cause
    cause = cause.cause while cause.respond_to?(:cause) && cause.cause && !cause.is_a?(Temporalio::Error::ApplicationError)
    Refused.new(cause.type, cause.message) if cause.is_a?(Temporalio::Error::ApplicationError) && cause.type
  end
end
