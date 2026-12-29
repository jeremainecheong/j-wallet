# frozen_string_literal: true

require "temporalio/client"

# The signed-in buyer's subscriptions, as calls to core, and what to tell them
# when core says no.
module Subscriptions
  V1 = Jwallet::Core::V1

  # core's error code => what the client gets.
  REFUSALS = {
    "insufficient_funds" => [:INSUFFICIENT_FUNDS, "Your balance does not cover this. Add money, or pay with a card."],
    "subscription_plan_closed" => [:NOT_PAYABLE, "The shop is not taking new members here at the moment."],
    "subscription_already_joined" => [:ALREADY_JOINED, "You already have this one."],
    "subscription_offer_changed" => [:OFFER_CHANGED, "The amount has changed since you opened this page. Nothing was charged."],
    "subscription_payment_under_way" => [:NOT_PAYABLE, "A payment is still going through. Try again in a moment."],
    "subscription_not_now" => [:NOT_PAYABLE, "That is not possible any more. Reload the page to see where it stands."],
    "subscription_not_theirs" => [:NOT_ALLOWED, "The shop paused this, so only the shop can start it again."],
    "subscription_card_unusable" => [:CARD_DECLINED, "That card cannot be used. Choose another one."],
    "subscription_payment_due" => [:NOT_PAYABLE, "A payment is overdue. Pay it first."],
    "subscription_used_up" => [:USED_UP, "That was the last one for now."],
    "subscription_nothing_included" => [:INVALID, "There is nothing to use here. Reload the page."],
    "payment_blocked" => [:STOPPED, "We could not take this payment. Try another way to pay."],
    "check_unavailable" => [:TRY_LATER, "We could not check this just now. Nothing has moved. Try again in a few minutes."],
    "resource_missing" => [:NOT_FOUND, "There is no such subscription on your account."],
    "parameter_invalid" => [:INVALID, "That is not possible here. Reload the page and try again."],
    "idempotency_key_reused" => [:INVALID, "Reload the page and try again."]
  }.freeze
  UNKNOWN = [GRPC::Aborted, GRPC::Unavailable, GRPC::DeadlineExceeded, Temporalio::Error].freeze
  RETRY = [:RETRY, "We could not confirm this. Try again; you will not be charged twice."].freeze

  module_function

  # What a plan's page shows, or nil when there is no such plan.
  def offer(core, code:, buyer_id:, deadline:)
    core.subscriptions.get_subscription_offer(V1::GetSubscriptionOfferRequest.new(code:, buyer_id: buyer_id.to_s), deadline:)
  rescue GRPC::NotFound
    nil
  end

  def list(core, buyer_id:, deadline:)
    core.subscriptions.list_buyer_subscriptions(V1::ListBuyerSubscriptionsRequest.new(buyer_id:), deadline:).subscriptions
  end

  # One of the buyer's own with its payments, or nil.
  def find(core, id:, buyer_id:, deadline:)
    core.subscriptions.get_subscription(V1::GetSubscriptionRequest.new(id:, buyer_id:), deadline:)
  rescue GRPC::NotFound, GRPC::InvalidArgument
    nil
  end

  # The plans of the same shop the buyer can move to. The page is worth showing without them.
  def switches(core, id:, buyer_id:, deadline:)
    core.subscriptions.list_subscription_switches(V1::ListSubscriptionSwitchesRequest.new(id:, buyer_id:), deadline:).switches
  rescue GRPC::BadStatus
    []
  end

  # The card payment that is under way for it, or nil.
  def attempt(core, found, deadline:)
    open = found.charges.find { it.status == "OPEN" } if found.subscription.payment_under_way
    return unless open

    core.card_payments.get_card_payment(V1::GetCardPaymentRequest.new(order_id: open.order_id), deadline:).attempt
  rescue GRPC::NotFound
    nil
  end

  # [user error code, message] for a refusal; raises what is not one.
  def refusal(error)
    return RETRY if UNKNOWN.any? { error.is_a?(it) }

    Kyc.refusal(error) || REFUSALS[error.metadata.to_h["error-code"]] || raise(error)
  end
end
