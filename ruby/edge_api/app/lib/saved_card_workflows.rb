# frozen_string_literal: true

require "jwallet/telemetry/temporal"
require "timeout"

# Starts the SaveCard and RemoveCard workflows (ruby/orchestrator), which
# make the Stripe calls for buyers' saved cards and bank accounts. Workflow names are strings so
# edge_api does not load orchestrator code.
module SavedCardWorkflows
  TASK_QUEUE = "jwallet-core"
  WAIT_SECONDS = 20

  # The card is not saved yet; retrying with the same key waits on the same
  # workflow.
  class StillSaving < StandardError; end

  # Stripe refused the card; message is Stripe's, safe to show the buyer.
  class CardRefused < StandardError; end

  module_function

  # Saves a card and returns the card hash core recorded. The workflow id
  # comes from the buyer's key, so a retried request joins the same save.
  def save(buyer_id:, payment_method_id:, key:)
    run("SaveCard", { "buyer_id" => buyer_id, "payment_method_id" => payment_method_id }, id: "save-card-#{buyer_id}-#{key}")
  end

  # Starts the workflow, or joins it, and waits for its result.
  def run(workflow, input, id:)
    handle = client.start_workflow(workflow, input, id:, task_queue: TASK_QUEUE,
                                                    id_conflict_policy: Temporalio::WorkflowIDConflictPolicy::USE_EXISTING)
    Timeout.timeout(WAIT_SECONDS) { handle.result }
  rescue Timeout::Error
    raise StillSaving, "still saving the card"
  rescue Temporalio::Error::WorkflowFailedError => e
    raise card_refusal(e) || e
  end

  # Links a bank account, recording from where and with what the buyer agreed
  # to be debited (Stripe's mandate). Same promises as save.
  def link_bank(buyer_id:, payment_method_id:, key:, ip_address:, user_agent:)
    run("LinkBank", { "buyer_id" => buyer_id, "payment_method_id" => payment_method_id, "ip_address" => ip_address,
                      "user_agent" => user_agent }, id: "link-bank-#{buyer_id}-#{key}")
  end

  # Detaches a removed card in Stripe in the background.
  def remove(saved_card_id:, payment_method_id:)
    client.start_workflow("RemoveCard", { "payment_method_id" => payment_method_id },
                          id: "remove-card-#{saved_card_id}", task_queue: TASK_QUEUE,
                          id_conflict_policy: Temporalio::WorkflowIDConflictPolicy::USE_EXISTING)
  end

  def card_refusal(error)
    cause = error.cause
    cause = cause.cause while cause.respond_to?(:cause) && cause.cause && !cause.is_a?(Temporalio::Error::ApplicationError)
    return unless cause.is_a?(Temporalio::Error::ApplicationError)
    # Core's refusals of a bank account are written for the buyer too.
    return CardRefused.new(cause.message) if %w[StripeCardError CoreFailedPrecondition].include?(cause.type)
    return CardRefused.new("This one cannot be saved. Try another.") if cause.type == "StripeInvalidRequest"

    nil
  end

  def client
    @client ||= Jwallet::Telemetry::Temporal.connect_for_requests
  end
end
