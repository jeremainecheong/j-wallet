# frozen_string_literal: true

require "jwallet/telemetry/temporal"

# Starts and signals PaymentWorkflow (ruby/orchestrator) for card payment
# attempts that core has committed. The workflow id is derived from the
# attempt, so starting twice (a caller retrying with the same idempotency key)
# is a no-op.
module PaymentWorkflows
  WORKFLOW = "PaymentWorkflow"
  TASK_QUEUE = "jwallet-core"

  module_function

  def workflow_id(attempt_id) = "card-payment-#{attempt_id}"

  # Returns true if this call started the workflow, false if it was already
  # running. Raises if Temporal cannot be reached.
  def start(attempt)
    client.start_workflow(WORKFLOW, input(attempt), id: workflow_id(attempt.attempt_id), task_queue: TASK_QUEUE)
    true
  rescue Temporalio::Error::WorkflowAlreadyStartedError
    false
  end

  # Sends "capture" or "cancel" to the attempt's workflow after core has
  # recorded the request (CAPTURE_REQUESTED / CANCEL_REQUESTED). Signal-with-
  # start, so a workflow whose start was lost, or whose run failed, is started
  # with the signal already queued. One that completed is not started again:
  # its attempt has ended, and the signal is moot. Returns false in that case.
  def signal(attempt, name, payload = {})
    start = Temporalio::Client::WithStartWorkflowOperation.new(
      WORKFLOW, input(attempt), id: workflow_id(attempt.attempt_id), task_queue: TASK_QUEUE,
                                id_reuse_policy: Temporalio::WorkflowIDReusePolicy::ALLOW_DUPLICATE_FAILED_ONLY
    )
    client.signal_with_start_workflow(name.to_s, payload, start_workflow_operation: start)
    true
  rescue Temporalio::Error::WorkflowAlreadyStartedError
    false
  end

  # attempt is a CardPaymentAttempt (order payments) or a CardAttemptToRun
  # (top-ups and the card leg of a split plan), which carries the workflow
  # kind ("capture" or "topup") but no customer.
  def input(attempt)
    input = {
      "attempt_id" => attempt.attempt_id, "order_id" => attempt.order_id.presence,
      "amount_minor" => attempt.amount.amount_minor, "currency" => attempt.amount.currency,
      "capture_method" => attempt.capture_method, "stripe_payment_method_id" => attempt.stripe_payment_method_id,
      "stripe_customer_id" => attempt.respond_to?(:stripe_customer_id) ? attempt.stripe_customer_id.presence : nil,
      # How old the attempt is decides whether Stripe may still be asked to
      # create its PaymentIntent, or only to find it.
      "created_at" => attempt.created_at.presence
    }.compact
    # Cards need no saying, so runs already recorded keep the input they had.
    input["payment_type"] = attempt.payment_type unless ["", "card"].include?(attempt.payment_type)
    input["recurring"] = attempt.recurring.presence if attempt.is_a?(Jwallet::Core::V1::CardPaymentAttempt)
    input["kind"] = attempt.kind if attempt.is_a?(Jwallet::Core::V1::CardAttemptToRun) && attempt.kind.present?
    input.compact
  end

  def client
    @client ||= Jwallet::Telemetry::Temporal.connect_for_requests
  end

  # Specs swap in a double.
  def client=(client)
    @client = client
  end
end
