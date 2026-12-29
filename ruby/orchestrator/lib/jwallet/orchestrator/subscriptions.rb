# frozen_string_literal: true

require "temporalio/retry_policy"
require "temporalio/workflow"
require "jwallet_proto"
require_relative "recovery/sweeper"

module Jwallet
  module Orchestrator
    # What shops' customers subscribed to. Core knows what is due and does it;
    # these ask it to, every minute, and run the card payments it starts.
    module Subscriptions
      V1 = Jwallet::Core::V1
      # Side by side, each with its own share of the subscriptions.
      LANES = 4
      BATCH = 50

      class << self
        attr_writer :stub

        def stub
          @stub ||= Jwallet::CoreStub.build(V1::SubscriptionsService, ENV.fetch("CORE_GRPC_ADDRESS", "localhost:50051"),
                                            caller: "orchestrator")
        end
      end

      # One lane, batch by batch, until nothing is due or time is up; what is
      # left waits for the next minute. A lost answer costs nothing: core does
      # each thing once, and the recovery sweep finds card payments whose
      # workflow was never started.
      class Run < Recovery::Sweeper
        activity_name "RunSubscriptions"

        TIME = 50

        def initialize(clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }, **)
          super(**)
          @clock = clock
        end

        # Input: {"lane", "lanes"}.
        def execute(input)
          counts = { "due" => 0, "started" => 0, "set_aside" => 0 }
          stop_at = @clock.call + TIME
          loop do
            answer = run(input)
            answer.attempts.each { start("PaymentWorkflow", payment(it), id: "card-payment-#{it.attempt_id}") }
            count(counts, answer)
            return counts if answer.due < BATCH || @clock.call >= stop_at

            heartbeat(counts)
          end
        end

        private

        def run(input)
          request = V1::RunSubscriptionsRequest.new(limit: BATCH, lane: input.fetch("lane"), lanes: input.fetch("lanes"))
          Subscriptions.stub.run_subscriptions(request, deadline: Time.now + 30)
        end

        def count(counts, answer)
          counts["due"] += answer.due
          counts["started"] += answer.attempts.size
          counts["set_aside"] += answer.set_aside
        end

        def payment(attempt)
          { "attempt_id" => attempt.attempt_id, "order_id" => attempt.order_id, "amount_minor" => attempt.amount.amount_minor,
            "currency" => attempt.amount.currency, "capture_method" => attempt.capture_method,
            "stripe_payment_method_id" => attempt.stripe_payment_method_id, "stripe_customer_id" => attempt.stripe_customer_id,
            "recurring" => attempt.recurring, "created_at" => attempt.created_at }
        end
      end

      # Run by the subscriptions schedule.
      class Sweep < Temporalio::Workflow::Definition
        workflow_name "SubscriptionsSweep"

        def execute(_input = nil)
          lanes = Array.new(LANES) do |lane|
            Temporalio::Workflow::Future.new do
              Temporalio::Workflow.execute_activity("RunSubscriptions", { "lane" => lane, "lanes" => LANES },
                                                    start_to_close_timeout: 120, heartbeat_timeout: 60,
                                                    retry_policy: Temporalio::RetryPolicy.new(max_attempts: 3))
            end
          end
          Temporalio::Workflow::Future.all_of(*lanes).wait
          lanes.map(&:result).reduce { |sum, one| sum.merge(one) { |_, a, b| a + b } }
        end
      end

      ACTIVITIES = [Run].freeze
      WORKFLOWS = [Sweep].freeze
    end
  end
end
