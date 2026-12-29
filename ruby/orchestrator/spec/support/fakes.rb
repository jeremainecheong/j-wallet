# frozen_string_literal: true

require "temporalio/activity"
require "temporalio/error"

# In-memory stand-ins for Stripe (the bridge's activities) and core
# (CardPaymentsService), registered under the same activity names.
module Fakes
  # Stripe's side: PaymentIntents by id, with scripted answers to create.
  class Stripe
    attr_reader :calls, :intents
    attr_accessor :create_outcome, :healthy, :refuse_changes, :paid_before_cancel

    def initialize
      @calls = []
      @intents = {}
      @create_outcome = "succeeded"
      @healthy = true
      @mutex = Mutex.new
    end

    def call(name, input)
      @mutex.synchronize do
        @calls << [name, input]
        raise Temporalio::Error::ApplicationError.new("stripe down", type: "StripeTransient") unless healthy

        public_send(name, input)
      end
    end

    def create(input)
      if create_outcome == "invalid"
        raise Temporalio::Error::ApplicationError.new("No such PaymentMethod", type: "StripeInvalidRequest",
                                                                               non_retryable: true)
      end

      id = "pi_#{input.fetch('attempt_id')}"
      @intents[id] ||= intent(id, input)
      @intents[id]
    end

    def retrieve(input) = @intents.fetch(input.fetch("payment_intent_id"))

    def find(input) = @intents.values.find { |pi| pi.dig("metadata", "jwallet_attempt_id") == input["attempt_id"] }

    def capture(input) = update(input, "succeeded")

    def cancel(input)
      @intents.fetch(input.fetch("payment_intent_id"))["status"] = "succeeded" if paid_before_cancel
      update(input, "canceled")
    end

    # What the buyer does in the 3DS window, or Stripe does on its own.
    def set_status(id, status) = @mutex.synchronize { @intents.fetch(id)["status"] = status }

    def names = @calls.map(&:first)

    private

    def update(input, status)
      pi = @intents.fetch(input.fetch("payment_intent_id"))
      if refuse_changes || %w[succeeded canceled].include?(pi["status"])
        raise Temporalio::Error::ApplicationError.new("unexpected state", type: "StripeInvalidRequest",
                                                                          non_retryable: true)
      end

      pi["status"] = status
      pi
    end

    def intent(id, input)
      status = create_outcome
      pi = { "id" => id, "object" => "payment_intent", "amount" => input["amount_minor"], "status" => status,
             "metadata" => { "jwallet_attempt_id" => input["attempt_id"] } }
      if status == "declined"
        pi["status"] = "requires_payment_method"
        pi["last_payment_error"] = { "code" => "card_declined", "decline_code" => "generic_decline" }
      end
      pi
    end
  end

  # Core's side: maps PaymentIntents to attempt statuses, forward-only.
  class Core
    STATUS = { "requires_action" => "REQUIRES_ACTION", "requires_capture" => "AUTHORIZED",
               "processing" => "PROCESSING", "succeeded" => "CAPTURED", "canceled" => "CANCELED" }.freeze

    attr_reader :log, :attempts

    def initialize(stripe)
      @stripe = stripe
      @log = []
      @attempts = Hash.new { |h, k| h[k] = { "attempt_id" => k, "status" => "PENDING", "payment_intent_id" => nil } }
    end

    def apply_payment_intent(attempt_id:, payment_intent:, source:)
      @log << [:apply, source, payment_intent["status"]]
      # "processing" is no news: the attempt stays as it is.
      status = STATUS[payment_intent["status"]] || attempts[attempt_id]["status"]
      status = "DECLINED" if %w[requires_payment_method canceled].include?(payment_intent["status"]) &&
                             payment_intent["last_payment_error"]
      # Like core, an AUTHORIZED report does not undo a capture or void the merchant already asked for.
      status = attempts[attempt_id]["status"] if status == "AUTHORIZED" && REQUESTED.include?(attempts[attempt_id]["status"])
      attempts[attempt_id].merge!("status" => status, "payment_intent_id" => payment_intent["id"])
    end

    REQUESTED = %w[CAPTURE_REQUESTED CANCEL_REQUESTED].freeze

    # What CaptureOrder / VoidCardAuthorization do in core before edge_api signals the workflow.
    def request(attempt_id, status) = attempts[attempt_id]["status"] = status

    def mark_outcome_unknown(attempt_id:, reason:)
      @log << [:unknown, reason]
      @stripe.healthy = true # Stripe comes back after the outage.
      attempts[attempt_id].merge!("status" => "UNKNOWN")
    end

    def fail_card_payment(attempt_id:, code:, message:)
      @log << [:fail, code, message]
      attempts[attempt_id].merge!("status" => "FAILED")
    end

    def get_card_payment(attempt_id:)
      @log << [:get, attempt_id]
      attempts[attempt_id]
    end

    def apply_stripe_event(stripe_event_id:)
      @log << [:event, stripe_event_id]
      attempts.values.first
    end
  end

  def self.stripe_activities(stripe)
    {
      "StripeCreatePaymentIntent" => :create, "StripeRetrievePaymentIntent" => :retrieve,
      "StripeFindPaymentIntent" => :find, "StripeCapturePaymentIntent" => :capture,
      "StripeCancelPaymentIntent" => :cancel
    }.map do |activity, method|
      Temporalio::Activity::Definition::Info.new(name: activity) { |input| stripe.call(method, input) }
    end
  end

  # Records MarkStripeEventApplied calls instead of updating a database.
  def self.mark_applied(applied)
    Temporalio::Activity::Definition::Info.new(name: "MarkStripeEventApplied") { |id| applied << id }
  end
end
