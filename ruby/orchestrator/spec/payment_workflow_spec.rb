# frozen_string_literal: true

require_relative "spec_helper"
require_relative "../lib/jwallet/orchestrator/workflows/payment"

RSpec.describe Jwallet::Orchestrator::Workflows::Payment do
  let(:env) { TemporalEnv.env }
  let(:stripe) { Fakes::Stripe.new }
  let(:core) { Fakes::Core.new(stripe) }
  let(:attempt_id) { SecureRandom.uuid }
  let(:input) do
    { "attempt_id" => attempt_id, "order_id" => SecureRandom.uuid, "kind" => "capture", "amount_minor" => 1000,
      "currency" => "USD", "capture_method" => "automatic", "stripe_payment_method_id" => "pm_card_visa",
      "created_at" => ago(0) }
  end

  # By the test server's clock, which every spec that waited has moved on.
  def ago(seconds) = (env.current_time - seconds).utc.iso8601

  # Runs a core worker and a Stripe worker, then yields a started workflow handle.
  def with_workflow(workflow_input = input)
    activities = Jwallet::Orchestrator::Activities
    core_worker = Temporalio::Worker.new(
      client: env.client, task_queue: "core-#{SecureRandom.uuid}", workflows: [described_class],
      activities: [activities::CoreApplyPaymentIntent, activities::CoreMarkOutcomeUnknown,
                   activities::CoreGetCardPayment, activities::CoreFailCardPayment].map { |klass| klass.new(core:) }
    )
    stripe_worker = Temporalio::Worker.new(
      client: env.client, task_queue: Jwallet::Orchestrator::STRIPE_TASK_QUEUE,
      activities: Fakes.stripe_activities(stripe)
    )
    Temporalio::Worker.run_all(core_worker, stripe_worker) do
      handle = env.client.start_workflow(described_class, workflow_input,
                                         id: "card-payment-#{attempt_id}", task_queue: core_worker.task_queue)
      yield handle
    end
  end

  def run_workflow(workflow_input = input)
    with_workflow(workflow_input, &:result)
  end

  def wait_for_status(handle, status)
    50.times do
      return if handle.query(:state)["status"] == status

      sleep 0.1
    end
    raise "workflow never reached #{status}: #{handle.query(:state)}"
  end

  it "captures an automatic-capture payment and reports it to core" do
    state = run_workflow
    expect(state).to include("status" => "CAPTURED", "payment_intent_id" => "pi_#{attempt_id}")
    expect(core.log).to eq([[:apply, "api", "succeeded"]])
    create_input = stripe.calls.first.last
    expect(create_input).to include("attempt_id" => attempt_id, "amount_minor" => 1000, "capture_method" => "automatic")
  end

  it "ends DECLINED when the card is declined, and cancels the PaymentIntent so it cannot be paid later" do
    stripe.create_outcome = "declined"
    expect(run_workflow["status"]).to eq("DECLINED")
    expect(stripe.names).to eq(%i[create cancel])
    expect(stripe.intents["pi_#{attempt_id}"]["status"]).to eq("canceled")
  end

  it "takes the payment when the buyer paid a declined PaymentIntent before it could be canceled" do
    stripe.create_outcome = "declined"
    stripe.paid_before_cancel = true
    expect(run_workflow["status"]).to eq("CAPTURED")
    expect(core.log).to eq([[:apply, "api", "succeeded"]])
  end

  it "fails the attempt when Stripe refuses the request outright" do
    stripe.create_outcome = "invalid"
    expect(run_workflow["status"]).to eq("FAILED")
    expect(core.log).to eq([[:fail, "StripeInvalidRequest", "No such PaymentMethod"]])
  end

  it "holds an authorization until told to capture" do
    stripe.create_outcome = "requires_capture"
    result = with_workflow(input.merge("capture_method" => "manual")) do |handle|
      wait_for_status(handle, "AUTHORIZED")
      handle.signal(:capture, {})
      handle.result
    end
    expect(result["status"]).to eq("CAPTURED")
    expect(stripe.names).to eq(%i[create capture])
  end

  it "voids an authorization on cancel" do
    stripe.create_outcome = "requires_capture"
    result = with_workflow(input.merge("capture_method" => "manual")) do |handle|
      wait_for_status(handle, "AUTHORIZED")
      handle.signal(:cancel, { "reason" => "requested_by_customer" })
      handle.result
    end
    expect(result["status"]).to eq("CANCELED")
    expect(stripe.calls.last).to eq([:cancel, { "attempt_id" => attempt_id, "payment_intent_id" => "pi_#{attempt_id}",
                                                "reason" => "requested_by_customer" }])
  end

  # The merchant's void commits in core, and the workflow re-reads the
  # PaymentIntent (a webhook or a poll) before edge_api's cancel signal lands.
  # Core answers CANCEL_REQUESTED (or CAPTURE_REQUESTED): carry it out.
  { "CANCEL_REQUESTED" => %w[CANCELED cancel], "CAPTURE_REQUESTED" => %w[CAPTURED capture] }.each do |requested, (final, call)|
    it "carries out a #{requested} it learns from core before the signal arrives" do
      stripe.create_outcome = "requires_capture"
      result = with_workflow(input.merge("capture_method" => "manual")) do |handle|
        wait_for_status(handle, "AUTHORIZED")
        core.request(attempt_id, requested)
        handle.signal(:stripe_event, { "stripe_event_id" => "evt_1", "type" => "payment_intent.amount_capturable_updated" })
        handle.result
      end
      expect(result["status"]).to eq(final)
      expect(stripe.names.last).to eq(call.to_sym)
    end
  end

  it "releases an authorization nobody captures before it expires" do
    stripe.create_outcome = "requires_capture"
    expect(run_workflow(input.merge("capture_method" => "manual"))["status"]).to eq("CANCELED")
    expect(stripe.calls.last.last["reason"]).to eq("abandoned")
    # It polled Stripe while it waited, in case a webhook was lost.
    expect(stripe.names).to include(:retrieve)
  end

  it "finishes 3D Secure when the webhook says the buyer completed it" do
    stripe.create_outcome = "requires_action"
    result = with_workflow do |handle|
      wait_for_status(handle, "REQUIRES_ACTION")
      stripe.set_status("pi_#{attempt_id}", "succeeded")
      handle.signal(:stripe_event, { "stripe_event_id" => "evt_1", "type" => "payment_intent.succeeded" })
      handle.result
    end
    expect(result["status"]).to eq("CAPTURED")
    expect(core.log.last).to eq([:apply, "lookup", "succeeded"])
  end

  it "waits days for a bank, reading Stripe now and then in case a webhook is lost" do
    stripe.create_outcome = "processing"
    result = with_workflow(input.merge("payment_type" => "us_bank_account")) do |handle|
      wait_for_status(handle, "PROCESSING")
      stripe.set_status("pi_#{attempt_id}", "succeeded")
      handle.result
    end
    expect(result["status"]).to eq("CAPTURED")
    expect(stripe.names).to eq(%i[create retrieve])
    expect(stripe.calls.first.last).to include("payment_type" => "us_bank_account")
  end

  it "cancels 3D Secure the buyer never completes" do
    stripe.create_outcome = "requires_action"
    expect(run_workflow["status"]).to eq("CANCELED")
  end

  it "never guesses an unknown outcome: it marks it, then replays the create with the same key" do
    stripe.healthy = false
    state = run_workflow
    expect(state["status"]).to eq("CAPTURED")
    expect(core.log.first.first).to eq(:unknown)
    expect(core.log.last).to eq([:apply, "lookup", "succeeded"])
    # Every create carried the same attempt id, so Stripe would dedupe them by key.
    creates = stripe.calls.filter_map { |name, i| i["attempt_id"] if name == :create }
    expect(creates.uniq).to eq([attempt_id])
    expect(stripe.intents.size).to eq(1)
  end

  # A run that was lost, failed or never started is replaced by a new one,
  # possibly days later, when Stripe has forgotten the idempotency key.
  describe "picking up an older attempt" do
    def older(age, **extra) = input.merge("created_at" => ago(age), **extra.transform_keys(&:to_s))

    # The PaymentIntent the lost run created.
    def stripe_has(status)
      stripe.create_outcome = status
      stripe.create(input)
    end

    def wake(handle) = handle.signal(:stripe_event, { "stripe_event_id" => "evt_1", "type" => "payment_intent.succeeded" })

    it "finds the PaymentIntent by search instead of creating a second one" do
      stripe_has("succeeded")
      expect(run_workflow(older(2 * 24 * 3600))["status"]).to eq("CAPTURED")
      expect(stripe.names).to eq([:find])
    end

    it "reads the PaymentIntent when core knows it, whatever its age" do
      stripe_has("succeeded")
      expect(run_workflow(older(600, payment_intent_id: "pi_#{attempt_id}"))["status"]).to eq("CAPTURED")
      expect(stripe.names).to eq([:retrieve])
    end

    it "never charges an attempt that did not reach Stripe within its first day: it fails" do
      expect(run_workflow(older(2 * 24 * 3600))["status"]).to eq("FAILED")
      expect(stripe.names).to eq([:find])
      expect(core.log).to eq([[:fail, "not_sent", "The payment never reached Stripe."]])
    end

    it "carries out a capture asked for while no workflow was running" do
      stripe_has("requires_capture")
      core.request(attempt_id, "CAPTURE_REQUESTED")
      expect(run_workflow(older(3 * 24 * 3600, payment_intent_id: "pi_#{attempt_id}"))["status"]).to eq("CAPTURED")
      expect(stripe.names).to eq(%i[retrieve capture])
    end

    it "asks core about the attempt when the caller did not say how old it is" do
      stripe_has("succeeded")
      core.attempts[attempt_id]["created_at"] = ago(2 * 24 * 3600)
      expect(run_workflow(input.except("created_at"))["status"]).to eq("CAPTURED")
      expect(stripe.names).to eq([:find])
    end

    it "does nothing for an attempt that has ended" do
      core.attempts[attempt_id].merge!("status" => "CAPTURED", "created_at" => ago(60))
      expect(run_workflow(input.except("created_at"))["status"]).to eq("CAPTURED")
      expect(stripe.names).to be_empty
    end

    it "waits instead of asking in a loop while Stripe is still processing" do
      stripe_has("processing")
      with_workflow(older(600, payment_intent_id: "pi_#{attempt_id}")) do |handle|
        sleep 1
        expect(stripe.names).to eq([:retrieve])
        stripe.set_status("pi_#{attempt_id}", "succeeded")
        wake(handle)
        expect(handle.result["status"]).to eq("CAPTURED")
      end
    end

    it "waits after a refused capture that changed nothing, then tries again" do
      stripe_has("requires_capture")
      core.request(attempt_id, "CAPTURE_REQUESTED")
      stripe.refuse_changes = true
      with_workflow(older(600, payment_intent_id: "pi_#{attempt_id}")) do |handle|
        sleep 1
        expect(stripe.names).to eq(%i[retrieve capture retrieve])
        stripe.refuse_changes = false
        wake(handle)
        expect(handle.result["status"]).to eq("CAPTURED")
      end
    end
  end

  it "notices an event that arrives while it is still talking to Stripe" do
    stripe.create_outcome = "requires_action"
    state = with_workflow do |handle|
      handle.signal(:stripe_event, { "stripe_event_id" => "evt_1", "type" => "payment_intent.requires_action" })
      wait_for_status(handle, "REQUIRES_ACTION")
      50.times { stripe.names.include?(:retrieve) ? break : sleep(0.1) }
      handle.signal(:cancel, {})
      handle.result
    end
    expect(state["status"]).to eq("CANCELED")
    expect(stripe.names).to eq(%i[create retrieve cancel])
  end
end
