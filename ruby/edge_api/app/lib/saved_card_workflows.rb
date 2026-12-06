# frozen_string_literal: true

require "temporalio/client"
require "timeout"

# Starts the SaveCard and RemoveCard workflows (ruby/orchestrator), which
# make the Stripe calls for buyers' saved cards. Workflow names are strings so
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
    handle = client.start_workflow(
      "SaveCard", { "buyer_id" => buyer_id, "payment_method_id" => payment_method_id },
      id: "save-card-#{buyer_id}-#{key}", task_queue: TASK_QUEUE,
      id_conflict_policy: Temporalio::WorkflowIDConflictPolicy::USE_EXISTING
    )
    Timeout.timeout(WAIT_SECONDS) { handle.result }
  rescue Timeout::Error
    raise StillSaving, "still saving the card"
  rescue Temporalio::Error::WorkflowFailedError => e
    raise card_refusal(e) || e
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
    return CardRefused.new(cause.message) if cause.type == "StripeCardError"
    return CardRefused.new("This card cannot be saved. Try another card.") if cause.type == "StripeInvalidRequest"

    nil
  end

  def client
    @client ||= Temporalio::Client.connect(ENV.fetch("TEMPORAL_ADDRESS", "localhost:7233"),
                                           ENV.fetch("TEMPORAL_NAMESPACE", "default"))
  end
end
