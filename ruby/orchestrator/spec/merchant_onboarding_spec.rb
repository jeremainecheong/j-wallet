# frozen_string_literal: true

require "securerandom"
require "temporalio/client"
require "temporalio/testing"
require "temporalio/worker"
require_relative "../lib/jwallet/orchestrator/onboarding"
require_relative "../lib/jwallet/orchestrator/stripe_events"

# Runs the onboarding workflow against fake Stripe and core activities that
# share an in-memory world: a Stripe account and core's last applied state.
module OnboardingFakes
  World = Struct.new(:calls, :account, :core_account_id, :merchant_id) do
    def verify!
      account.merge!("capabilities" => { "transfers" => "active" }, "payouts_enabled" => true, "details_submitted" => true)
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

  GET_REQUEST = fake("CoreGetConnectedAccountRequest") do |merchant_id|
    { "merchant_id" => merchant_id, "idempotency_key" => "key-#{merchant_id}",
      "stripe_account_id" => @world.core_account_id.to_s }
  end
  CREATE = fake("StripeCreateConnectedAccount") do |input|
    raise "wrong key" unless input["idempotency_key"] == "key-#{input['merchant_id']}"

    { "account_id" => @world.account["id"] }
  end
  RECORD = fake("CoreRecordConnectedAccount") { |input| @world.core_account_id = input["stripe_account_id"] }
  RETRIEVE = fake("StripeRetrieveAccount") do |_input|
    { "snapshot" => @world.account.dup, "observed_at" => Time.now.utc.iso8601(6) }
  end
  APPLY = fake("CoreApplyAccountSnapshot") do |input|
    verified = input["snapshot"]["capabilities"]["transfers"] == "active"
    { "stripe_account_id" => input["snapshot"]["id"], "verification_status" => verified ? "VERIFIED" : "ACTION_REQUIRED" }
  end
  LINK = fake("StripeCreateAccountLink") { |input| { "url" => "https://connect.example/#{input['account_id']}", "expires_at" => 1 } }
  FIND = fake("CoreFindMerchantByAccount") { |_account_id| @world.merchant_id }

  # Delivers a Stripe event through the handler, as StripeEventWorkflow does.
  class DeliverEvent < Temporalio::Workflow::Definition
    def execute(event) = Jwallet::Orchestrator::StripeEvents::ConnectedAccount.call(event)
  end
end

RSpec.describe Jwallet::Orchestrator::Workflows::MerchantOnboarding do
  let(:merchant_id) { SecureRandom.uuid }
  let(:world) do
    account = { "id" => "acct_#{SecureRandom.hex(4)}", "capabilities" => { "transfers" => "inactive" },
                "payouts_enabled" => false }
    OnboardingFakes::World.new([], account)
  end

  # Uses the time-skipping test server, or a running Temporal at
  # TEMPORAL_ADDRESS where the test server cannot be downloaded.
  def with_client(&)
    return yield Temporalio::Client.connect(ENV.fetch("TEMPORAL_ADDRESS"), "default") if ENV["TEMPORAL_ADDRESS"]

    Temporalio::Testing::WorkflowEnvironment.start_time_skipping { |env| yield env.client }
  end

  def with_worker
    with_client do |client|
      worker = Temporalio::Worker.new(
        client:, task_queue: Jwallet::Orchestrator::TASK_QUEUE,
        workflows: [described_class, OnboardingFakes::DeliverEvent],
        activities: [OnboardingFakes::GET_REQUEST, OnboardingFakes::CREATE, OnboardingFakes::RECORD, OnboardingFakes::APPLY, OnboardingFakes::FIND].map { |a| a.new(world) }
      )
      stripe = Temporalio::Worker.new(client:, task_queue: Jwallet::Orchestrator::STRIPE_TASK_QUEUE,
                                      activities: [OnboardingFakes::RETRIEVE, OnboardingFakes::LINK].map { |a| a.new(world) } + [OnboardingFakes::CREATE.new(world)])
      Temporalio::Worker.run_all(worker, stripe) { yield client }
    end
  end

  def event(type = "account.updated")
    account_id = world.account["id"]
    { "stripe_event_id" => "evt_#{SecureRandom.hex(4)}", "type" => type, "object_id" => account_id, "account" => account_id,
      "object" => { "id" => account_id, "metadata" => { "jwallet_merchant_id" => merchant_id } } }
  end

  def eventual_status(handle)
    50.times do
      status = handle.query(described_class.state)["verification_status"]
      return status unless status == "ACCOUNT_PENDING"

      sleep 0.1
    end
  end

  it "creates the account once, hands out links and finishes when Stripe verifies the merchant" do
    with_worker do |client|
      handle = Jwallet::Orchestrator::Onboarding.start(client, merchant_id)
      Jwallet::Orchestrator::Onboarding.start(client, merchant_id)

      link = Jwallet::Orchestrator::Onboarding.onboarding_link(client, merchant_id, return_url: "https://r", refresh_url: "https://f")
      expect(link["url"]).to eq("https://connect.example/#{world.account['id']}")
      expect(eventual_status(handle)).to eq("ACTION_REQUIRED")

      world.verify!
      client.execute_workflow(OnboardingFakes::DeliverEvent, event, id: "stripe-event-#{SecureRandom.uuid}", task_queue: Jwallet::Orchestrator::TASK_QUEUE)

      expect(handle.result).to include("verification_status" => "VERIFIED", "stripe_account_id" => world.account["id"])
      expect(world.calls.count("StripeCreateConnectedAccount")).to eq(1)
    end
  end

  it "re-reads the account daily without webhooks" do
    skip "needs the time-skipping test server" if ENV["TEMPORAL_ADDRESS"]
    with_worker do |client|
      handle = Jwallet::Orchestrator::Onboarding.start(client, merchant_id)
      handle.query(described_class.state)
      world.verify!
      expect(handle.result["verification_status"]).to eq("VERIFIED")
    end
  end

  it "applies events directly once the workflow has ended" do
    world.core_account_id = world.account["id"]
    world.merchant_id = merchant_id
    with_worker do |client|
      capability_event = event("capability.updated").merge("object" => { "id" => "transfers" })
      client.execute_workflow(OnboardingFakes::DeliverEvent, capability_event,
                              id: "stripe-event-#{SecureRandom.uuid}", task_queue: Jwallet::Orchestrator::TASK_QUEUE)
      expect(world.calls).to eq(%w[CoreFindMerchantByAccount StripeRetrieveAccount CoreApplyAccountSnapshot])
    end
  end

  it "routes Connect account and capability events to the onboarding handler" do
    %w[account.updated account.application.deauthorized capability.updated].each do |type|
      expect(Jwallet::Orchestrator::StripeEvents.handler_for(type)).to eq(Jwallet::Orchestrator::StripeEvents::ConnectedAccount)
    end
  end
end
