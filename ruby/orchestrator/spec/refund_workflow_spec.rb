# frozen_string_literal: true

require_relative "spec_helper"
require_relative "../lib/jwallet/orchestrator/workflows/refund"
require_relative "../lib/jwallet/orchestrator/workflows/stripe_event"

# In-memory Stripe refunds and core RefundsService for the refund workflow.
module RefundFakes
  class Stripe
    attr_reader :calls
    attr_accessor :create_status, :refuse
    attr_writer :on_create

    def initialize
      @calls = []
      @refunds = {}
      @create_status = "succeeded"
      @mutex = Mutex.new
    end

    def create(input)
      @mutex.synchronize do
        @calls << [:create, input]
        if refuse
          raise Temporalio::Error::ApplicationError.new("Charge has already been refunded", type: "StripeInvalidRequest",
                                                                                            non_retryable: true)
        end

        @on_create&.call
        id = "re_#{input.fetch('refund_id')}"
        @refunds[id] ||= { "id" => id, "object" => "refund", "status" => create_status, "amount" => input["amount_minor"],
                           "metadata" => { "jwallet_refund_id" => input["refund_id"] } }
      end
    end

    def retrieve(input)
      @mutex.synchronize do
        @calls << [:retrieve, input]
        @refunds.fetch(input.fetch("stripe_refund_id")).dup
      end
    end

    def settle(id, status, failure_reason: nil)
      @mutex.synchronize { @refunds.fetch(id).merge!("status" => status, "failure_reason" => failure_reason).compact }
    end

    def activities
      [Temporalio::Activity::Definition::Info.new(name: "StripeCreateRefund") { |input| create(input) },
       Temporalio::Activity::Definition::Info.new(name: "StripeRetrieveRefund") { |input| retrieve(input) }]
    end
  end

  class Core
    attr_reader :log

    def initialize
      @log = []
      @refunds = Hash.new { |h, k| h[k] = { "refund_id" => k, "status" => "PENDING", "stripe_refund_id" => nil } }
    end

    def attach_stripe_refund(refund_id:, stripe_refund_id:)
      @log << [:attach, stripe_refund_id]
      @refunds[refund_id].merge!("stripe_refund_id" => stripe_refund_id)
    end

    def complete_card_refund(refund_id:, stripe_refund_id:)
      @log << [:complete, stripe_refund_id]
      @refunds[refund_id].merge!("status" => "SUCCEEDED", "stripe_refund_id" => stripe_refund_id)
    end

    def fail_card_refund(refund_id:, failure_reason:)
      @log << [:fail, failure_reason]
      @refunds[refund_id].merge!("status" => "FAILED")
    end
  end
end

RSpec.describe Jwallet::Orchestrator::Workflows::Refund do
  let(:env) { TemporalEnv.env }
  let(:stripe) { RefundFakes::Stripe.new }
  let(:core) { RefundFakes::Core.new }
  let(:refund_id) { SecureRandom.uuid }
  let(:input) do
    { "refund_id" => refund_id, "payment_intent_id" => "pi_1", "amount_minor" => 500, "currency" => "USD",
      "reason" => "requested_by_customer" }
  end

  def core_activities
    activities = Jwallet::Orchestrator::Activities
    [activities::CoreAttachStripeRefund, activities::CoreCompleteCardRefund, activities::CoreFailCardRefund]
      .map { |klass| klass.new(refunds: core) }
  end

  def with_workflow
    core_worker = Temporalio::Worker.new(
      client: env.client, task_queue: "core-#{SecureRandom.uuid}",
      workflows: [described_class, Jwallet::Orchestrator::Workflows::StripeEvent],
      activities: core_activities + [Fakes.mark_applied([])]
    )
    stripe_worker = Temporalio::Worker.new(client: env.client, task_queue: Jwallet::Orchestrator::STRIPE_TASK_QUEUE,
                                           activities: stripe.activities)
    Temporalio::Worker.run_all(core_worker, stripe_worker) do
      handle = env.client.start_workflow(described_class, input, id: "refund-#{refund_id}", task_queue: core_worker.task_queue)
      yield handle, core_worker.task_queue
    end
  end

  def wait_until
    50.times do
      return if yield

      sleep 0.1
    end
    raise "condition never held"
  end

  it "refunds at Stripe with the refund id as key, stores the re_ id, then completes in core" do
    state = with_workflow { |handle, _| handle.result }

    expect(state).to include("status" => "SUCCEEDED", "stripe_refund_id" => "re_#{refund_id}")
    expect(core.log).to eq([[:attach, "re_#{refund_id}"], [:complete, "re_#{refund_id}"]])
    expect(stripe.calls.first.last).to eq(input.except("currency"))
  end

  it "fails the refund in core when Stripe refuses it, so the merchant gets the money back" do
    stripe.refuse = true
    state = with_workflow { |handle, _| handle.result }

    expect(state["status"]).to eq("FAILED")
    expect(core.log).to eq([[:fail, "stripe refused: Charge has already been refunded"]])
  end

  it "waits while Stripe's refund is pending and finishes on the refund.updated webhook" do
    stripe.create_status = "pending"
    state = with_workflow do |handle, queue|
      wait_until { core.log.include?([:attach, "re_#{refund_id}"]) }
      stripe.settle("re_#{refund_id}", "failed", failure_reason: "expired_or_canceled_card")
      event = { "stripe_event_id" => "evt_#{SecureRandom.hex(4)}", "type" => "refund.updated", "object_id" => "re_#{refund_id}",
                "account" => nil, "object" => stripe.retrieve({ "stripe_refund_id" => "re_#{refund_id}" }) }
      env.client.execute_workflow(Jwallet::Orchestrator::Workflows::StripeEvent, event,
                                  id: "stripe-event-#{event['stripe_event_id']}", task_queue: queue)
      handle.result
    end

    expect(state["status"]).to eq("FAILED")
    expect(core.log.first).to eq([:attach, "re_#{refund_id}"])
    expect(core.log).to include([:fail, "expired_or_canceled_card"])
  end

  it "re-reads Stripe at once for an event that arrived while it was still creating the refund" do
    stripe.create_status = "pending"
    creating = Queue.new
    signalled = Queue.new
    stripe.on_create = lambda do
      creating << true
      signalled.pop
    end
    state = with_workflow do |handle, _|
      creating.pop
      handle.signal(:stripe_event, { "stripe_event_id" => "evt_1", "type" => "refund.updated" })
      signalled << true
      wait_until { stripe.calls.map(&:first).include?(:retrieve) }
      stripe.settle("re_#{refund_id}", "succeeded")
      handle.signal(:stripe_event, { "stripe_event_id" => "evt_2", "type" => "refund.updated" })
      handle.result
    end

    expect(state["status"]).to eq("SUCCEEDED")
  end
end
