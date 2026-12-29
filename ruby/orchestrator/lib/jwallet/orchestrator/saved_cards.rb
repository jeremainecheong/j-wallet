# frozen_string_literal: true

require "grpc"
require "jwallet_proto"
require "temporalio/activity"
require "temporalio/error"
require "temporalio/workflow"
require_relative "../orchestrator"

module Jwallet
  module Orchestrator
    # Buyers' saved cards. Core owns the identity tables and the Stripe
    # Customer id; these workflows make the Stripe calls in between.
    module SavedCards
      V1 = Jwallet::Core::V1

      CORE = { start_to_close_timeout: 10, retry_policy: Temporalio::RetryPolicy.new(max_interval: 30) }.freeze
      # A buyer waits on SaveCard, so Stripe calls give up within minutes
      # rather than hours; the buyer can try again.
      STRIPE = { task_queue: STRIPE_TASK_QUEUE, start_to_close_timeout: 15, schedule_to_close_timeout: 300,
                 retry_policy: Temporalio::RetryPolicy.new(max_interval: 30) }.freeze
      DETACH = { task_queue: STRIPE_TASK_QUEUE, start_to_close_timeout: 30,
                 retry_policy: Temporalio::RetryPolicy.new(max_interval: 3600) }.freeze

      # Business errors from core will not fix themselves.
      NON_RETRYABLE = [GRPC::InvalidArgument, GRPC::NotFound, GRPC::FailedPrecondition].freeze

      class << self
        attr_writer :stub

        def stub
          @stub ||= Jwallet::CoreStub.build(V1::BuyersService, ENV.fetch("CORE_GRPC_ADDRESS", "localhost:50051"),
                                            caller: "orchestrator")
        end

        def call(method, request)
          stub.public_send(method, request)
        rescue *NON_RETRYABLE => e
          raise Temporalio::Error::ApplicationError.new(e.details, type: "Core#{e.class.name.split('::').last}",
                                                                   non_retryable: true)
        end

        def card_hash(card)
          { "id" => card.id, "stripe_payment_method_id" => card.stripe_payment_method_id, "brand" => card.brand,
            "last4" => card.last4, "exp_month" => card.exp_month, "exp_year" => card.exp_year,
            "is_default" => card.is_default }
        end
      end

      # Input: buyer_id. Returns {buyer_id, email, stripe_customer_id ("" if
      # none), customer_idempotency_key}.
      class CoreGetCardSetup < Temporalio::Activity::Definition
        def execute(buyer_id)
          SavedCards.call(:get_card_setup, V1::GetCardSetupRequest.new(buyer_id:)).to_h.transform_keys(&:to_s)
        end
      end

      # Input: {buyer_id, stripe_customer_id}. Returns the buyer's Customer id.
      class CoreRecordStripeCustomer < Temporalio::Activity::Definition
        def execute(input)
          request = V1::RecordStripeCustomerRequest.new(buyer_id: input.fetch("buyer_id"),
                                                        stripe_customer_id: input.fetch("stripe_customer_id"))
          SavedCards.call(:record_stripe_customer, request).stripe_customer_id
        end
      end

      # Input: {buyer_id, payment_method_id, brand, last4, exp_month,
      # exp_year}. Returns the saved card.
      class CoreRecordSavedPaymentMethod < Temporalio::Activity::Definition
        def execute(input)
          request = V1::RecordSavedPaymentMethodRequest.new(
            buyer_id: input.fetch("buyer_id"), stripe_payment_method_id: input.fetch("payment_method_id"),
            brand: input.fetch("brand"), last4: input.fetch("last4"),
            exp_month: Integer(input.fetch("exp_month")), exp_year: Integer(input.fetch("exp_year"))
          )
          SavedCards.card_hash(SavedCards.call(:record_saved_payment_method, request).payment_method)
        end
      end

      ACTIVITIES = [CoreGetCardSetup, CoreRecordStripeCustomer, CoreRecordSavedPaymentMethod].freeze

      # Saves one card for a buyer: makes sure the buyer has a Stripe
      # Customer (created once, with a key derived from the buyer), attaches
      # the card in Stripe, and records it in core. Returns the saved card.
      #
      # Id: save-card-<buyer_id>-<client key>. edge_api starts it with
      # USE_EXISTING and waits for the result, so a retried request returns
      # the same card. A card Stripe refuses fails the workflow with the
      # StripeCardError as the cause.
      class SaveCard < Temporalio::Workflow::Definition
        def self.workflow_id(buyer_id, key) = "save-card-#{buyer_id}-#{key}"

        # Input: {"buyer_id", "payment_method_id"}.
        def execute(input)
          buyer_id = input.fetch("buyer_id")
          customer_id = ensure_customer(buyer_id)
          card = Temporalio::Workflow.execute_activity(
            "StripeAttachPaymentMethod",
            { "payment_method_id" => input.fetch("payment_method_id"), "customer_id" => customer_id,
              "idempotency_key" => "jwallet-#{Temporalio::Workflow.info.workflow_id}" },
            **STRIPE
          )
          core("CoreRecordSavedPaymentMethod", card.merge("buyer_id" => buyer_id))
        end

        private

        def ensure_customer(buyer_id)
          setup = core("CoreGetCardSetup", buyer_id)
          return setup["stripe_customer_id"] unless setup["stripe_customer_id"].to_s.empty?

          created = Temporalio::Workflow.execute_activity("StripeCreateCustomer", setup, **STRIPE)
          core("CoreRecordStripeCustomer", { "buyer_id" => buyer_id, "stripe_customer_id" => created.fetch("customer_id") })
        end

        def core(activity, input) = Temporalio::Workflow.execute_activity(activity, input, **CORE)
      end

      # Detaches a card the buyer removed (core already hides it). Retries
      # until Stripe answers. Id: remove-card-<saved card id>.
      class RemoveCard < Temporalio::Workflow::Definition
        def self.workflow_id(saved_card_id) = "remove-card-#{saved_card_id}"

        # Input: {"payment_method_id"}.
        def execute(input)
          Temporalio::Workflow.execute_activity("StripeDetachPaymentMethod",
                                                { "payment_method_id" => input.fetch("payment_method_id") }, **DETACH)
        end
      end

      WORKFLOWS = [SaveCard, RemoveCard].freeze
    end
  end
end
