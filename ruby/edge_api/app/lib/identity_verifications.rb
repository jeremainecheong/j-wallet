# frozen_string_literal: true

require "temporalio/client"

# Runs a buyer's identity check through the BuyerVerification workflow
# (ruby/orchestrator), which creates the Stripe Identity session and keeps
# core in step with it. The workflow id is derived from core's check, so
# starting twice joins the running workflow.
module IdentityVerifications
  WORKFLOW = "BuyerVerification"
  TASK_QUEUE = "jwallet-core"

  module_function

  def workflow_id(check_id) = "buyer-verification-#{check_id}"

  # Starts or joins the check's workflow and returns {"url", "check_status"}:
  # Stripe's hosted page while the buyer still has to submit, else url nil.
  def link(check_id)
    client.start_workflow(WORKFLOW, { "check_id" => check_id, "return_url" => return_url },
                          id: workflow_id(check_id), task_queue: TASK_QUEUE,
                          id_conflict_policy: Temporalio::WorkflowIDConflictPolicy::USE_EXISTING)
    client.workflow_handle(workflow_id(check_id)).execute_update("verification_link", nil)
  end

  # Where Stripe sends the buyer back. Configured on the server, never taken
  # from the request, so the hosted page cannot be turned into an open redirect.
  def return_url = ENV.fetch("IDENTITY_RETURN_URL", "http://localhost:3000/wallet/verify?returned=1")

  def client = PaymentWorkflows.client
end
