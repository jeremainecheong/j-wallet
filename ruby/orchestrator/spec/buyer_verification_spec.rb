# frozen_string_literal: true

require "securerandom"
require "temporalio/client"
require "temporalio/testing"
require "temporalio/worker"
require_relative "../lib/jwallet/orchestrator/workflows/buyer_verification"
require_relative "../lib/jwallet/orchestrator/stripe_events"

# Runs the buyer verification workflow against fake Stripe and core
# activities that share an in-memory world: one Stripe Identity session and
# the check core last applied.
module IdentityFakes
  World = Struct.new(:calls, :session, :core_session_id, :latest_check_id, :check_id) do
    def finish!(outcome)
      if outcome == "verified"
        session.merge!("status" => "verified", "last_error" => nil, "url" => nil)
      else
        session.merge!("status" => "requires_input", "last_error" => { "code" => outcome })
      end
    end
  end

  def self.fake(name, &)
    Class.new(Temporalio::Activity::Definition) do
      activity_name name
      define_method(:initialize) { |world| @world = world }
      define_method(:execute) do |input|
        @world.calls << name
        instance_exec(input, &)
      end
    end
  end

  GET_REQUEST = fake("CoreGetVerificationRequest") do |check_id|
    { "check_id" => check_id, "buyer_id" => "b-1", "idempotency_key" => "identity-check-#{check_id}",
      "session_id" => @world.core_session_id.to_s, "status" => "PENDING" }
  end
  CREATE = fake("StripeCreateVerificationSession") do |input|
    raise "wrong key" unless input["idempotency_key"] == "identity-check-#{input['check_id']}"
    raise "no return url" unless input["return_url"] == "https://app/wallet/verify"

    { "session_id" => @world.session["id"] }
  end
  RECORD = fake("CoreRecordVerificationSession") { |input| @world.core_session_id = input["session_id"] }
  RETRIEVE = fake("StripeRetrieveVerificationSession") do |_input|
    session = @world.session
    { "snapshot" => session.slice("id", "status", "last_error"), "observed_at" => Time.now.utc.iso8601(6),
      "url" => session["status"] == "requires_input" ? "https://verify.example/#{session['id']}" : nil }
  end
  STATUS = { "requires_input" => "PENDING", "processing" => "PROCESSING", "verified" => "VERIFIED",
             "canceled" => "CANCELED" }.freeze
  APPLY = fake("CoreApplyVerificationSnapshot") do |input|
    snapshot = input["snapshot"]
    status = snapshot["last_error"] ? "REQUIRES_INPUT" : STATUS.fetch(snapshot["status"])
    { "buyer_id" => "b-1", "tier" => status == "VERIFIED" ? "VERIFIED" : "BASIC",
      "check_id" => @world.latest_check_id || @world.check_id, "check_status" => status, "last_error_code" => "" }
  end

  # Delivers a Stripe event through the handler, as StripeEventWorkflow does.
  class DeliverEvent < Temporalio::Workflow::Definition
    def execute(event) = Jwallet::Orchestrator::StripeEvents::IdentitySession.call(event)
  end
end

RSpec.describe Jwallet::Orchestrator::Workflows::BuyerVerification do
  let(:check_id) { SecureRandom.uuid }
  let(:world) do
    IdentityFakes::World.new([], { "id" => "vs_#{SecureRandom.hex(4)}", "status" => "requires_input", "last_error" => nil },
                             nil, nil, check_id)
  end
  let(:queue) { Jwallet::Orchestrator::TASK_QUEUE }

  def with_client(&)
    return yield Temporalio::Client.connect(ENV.fetch("TEMPORAL_ADDRESS"), "default") if ENV["TEMPORAL_ADDRESS"]

    Temporalio::Testing::WorkflowEnvironment.start_time_skipping { |env| yield env.client }
  end

  def with_worker
    with_client do |client|
      core = [IdentityFakes::GET_REQUEST, IdentityFakes::RECORD, IdentityFakes::APPLY].map { |a| a.new(world) }
      worker = Temporalio::Worker.new(client:, task_queue: queue, workflows: [described_class, IdentityFakes::DeliverEvent],
                                      activities: core)
      stripe = Temporalio::Worker.new(client:, task_queue: Jwallet::Orchestrator::STRIPE_TASK_QUEUE,
                                      activities: [IdentityFakes::CREATE, IdentityFakes::RETRIEVE].map { |a| a.new(world) })
      Temporalio::Worker.run_all(worker, stripe) { yield client }
    end
  end

  def start(client)
    client.start_workflow(described_class, { "check_id" => check_id, "return_url" => "https://app/wallet/verify" },
                          id: described_class.workflow_id(check_id), task_queue: queue,
                          id_conflict_policy: Temporalio::WorkflowIDConflictPolicy::USE_EXISTING)
  end

  def deliver(client, type)
    event = { "stripe_event_id" => "evt_#{SecureRandom.hex(4)}", "type" => type, "object_id" => world.session["id"],
              "object" => { "id" => world.session["id"],
                            "metadata" => { "jwallet_workflow_id" => described_class.workflow_id(check_id) } } }
    client.execute_workflow(IdentityFakes::DeliverEvent, event, id: "stripe-event-#{SecureRandom.uuid}", task_queue: queue)
  end

  def eventually(handle)
    50.times do
      state = handle.query(described_class.state)
      return state if yield(state)

      sleep 0.1
    end
    handle.query(described_class.state)
  end

  it "creates the session once, hands out its URL, waits through a failed attempt and ends when verified" do
    with_worker do |client|
      handle = start(client)
      start(client)

      link = handle.execute_update(described_class.verification_link, nil)
      expect(link).to include("url" => "https://verify.example/#{world.session['id']}")

      world.finish!("document_expired")
      deliver(client, "identity.verification_session.requires_input")
      expect(eventually(handle) { |s| s["check_status"] == "REQUIRES_INPUT" }["check_status"]).to eq("REQUIRES_INPUT")

      world.finish!("verified")
      deliver(client, "identity.verification_session.verified")
      expect(handle.result).to include("check_status" => "VERIFIED", "tier" => "VERIFIED", "session_id" => world.session["id"])
      expect(world.calls.count("StripeCreateVerificationSession")).to eq(1)
    end
  end

  it "resumes an existing session instead of creating another" do
    world.core_session_id = world.session["id"]
    world.finish!("verified")
    with_worker do |client|
      expect(start(client).result).to include("check_status" => "VERIFIED")
      expect(world.calls).not_to include("StripeCreateVerificationSession", "CoreRecordVerificationSession")
    end
  end

  it "ends when a newer check supersedes this one" do
    with_worker do |client|
      handle = start(client)
      eventually(handle) { |s| s["session_id"] }
      world.latest_check_id = SecureRandom.uuid
      deliver(client, "identity.verification_session.processing")
      expect(handle.result).to include("superseded" => true)
    end
  end

  it "applies an event directly once the workflow has ended" do
    world.finish!("verified")
    with_worker do |client|
      deliver(client, "identity.verification_session.verified")
      expect(world.calls).to eq(%w[StripeRetrieveVerificationSession CoreApplyVerificationSnapshot])
    end
  end
end
