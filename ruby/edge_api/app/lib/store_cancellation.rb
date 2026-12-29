# frozen_string_literal: true

# Cancels an order placed ahead, for the shop or the customer. Money on a card
# goes back through Stripe, which a workflow sees to. If starting one fails,
# trying again with the same key finds the same refunds and starts them.
module StoreCancellation
  module_function

  # Returns the order as the shop sees it.
  def call(core, request, deadline:)
    answer = core.store.cancel_store_order(request, deadline:)
    answer.refunds.each { |refund| RefundWorkflows.start(refund) if RefundWorkflows.needs_workflow?(refund) }
    answer.order
  end
end
