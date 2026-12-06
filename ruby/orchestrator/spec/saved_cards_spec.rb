# frozen_string_literal: true

require "securerandom"
require "temporalio/client"
require "temporalio/testing"
require "temporalio/worker"
require_relative "../lib/jwallet/orchestrator/saved_cards"

# Runs SaveCard and RemoveCard against fake Stripe and core activities that
# share an in-memory world.
module SavedCardFakes
  World = Struct.new(:calls, :customer_id, :declined) do
    def count(name) = calls.count(name)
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

  SETUP = fake("CoreGetCardSetup") do |buyer_id|
    { "buyer_id" => buyer_id, "email" => "ana@example.com", "stripe_customer_id" => @world.customer_id.to_s,
      "customer_idempotency_key" => "jwallet-buyer-customer-#{buyer_id}" }
  end
  CREATE_CUSTOMER = fake("StripeCreateCustomer") do |input|
    raise "wrong key" unless input["customer_idempotency_key"] == "jwallet-buyer-customer-#{input['buyer_id']}"

    { "customer_id" => "cus_new" }
  end
  RECORD_CUSTOMER = fake("CoreRecordStripeCustomer") { |input| @world.customer_id ||= input["stripe_customer_id"] }
  ATTACH = fake("StripeAttachPaymentMethod") do |input|
    if @world.declined
      raise Temporalio::Error::ApplicationError.new("Your card has expired.", { "code" => "expired_card" },
                                                    type: "StripeCardError", non_retryable: true)
    end
    raise "no customer" unless input["customer_id"] == @world.customer_id
    raise "no key" unless input["idempotency_key"].start_with?("jwallet-save-card-")

    { "payment_method_id" => "pm_saved", "brand" => "visa", "last4" => "4242", "exp_month" => 12, "exp_year" => 2034 }
  end
  RECORD_CARD = fake("CoreRecordSavedPaymentMethod") { |input| input.slice("brand", "last4").merge("id" => "card-1") }
  DETACH = fake("StripeDetachPaymentMethod") { |_input| { "detached" => true } }
end

RSpec.describe Jwallet::Orchestrator::SavedCards do
  let(:world) { SavedCardFakes::World.new([], nil, false) }
  let(:buyer_id) { SecureRandom.uuid }

  # Uses the time-skipping test server, or a running Temporal at
  # TEMPORAL_ADDRESS (namespace TEMPORAL_NAMESPACE) where it cannot be downloaded.
  def with_client(&)
    if ENV["TEMPORAL_ADDRESS"]
      return yield Temporalio::Client.connect(ENV.fetch("TEMPORAL_ADDRESS"), ENV.fetch("TEMPORAL_NAMESPACE", "default"))
    end

    Temporalio::Testing::WorkflowEnvironment.start_time_skipping { |env| yield env.client }
  end

  def with_worker
    with_client do |client|
      core = Temporalio::Worker.new(
        client:, task_queue: Jwallet::Orchestrator::TASK_QUEUE, workflows: described_class::WORKFLOWS,
        activities: [SavedCardFakes::SETUP, SavedCardFakes::RECORD_CUSTOMER, SavedCardFakes::RECORD_CARD].map { |a| a.new(world) }
      )
      stripe = Temporalio::Worker.new(
        client:, task_queue: Jwallet::Orchestrator::STRIPE_TASK_QUEUE,
        activities: [SavedCardFakes::CREATE_CUSTOMER, SavedCardFakes::ATTACH, SavedCardFakes::DETACH].map { |a| a.new(world) }
      )
      Temporalio::Worker.run_all(core, stripe) { yield client }
    end
  end

  def save(client, key = SecureRandom.uuid)
    client.execute_workflow(described_class::SaveCard, { "buyer_id" => buyer_id, "payment_method_id" => "pm_card_visa" },
                            id: described_class::SaveCard.workflow_id(buyer_id, key),
                            task_queue: Jwallet::Orchestrator::TASK_QUEUE)
  end

  it "creates the buyer's Customer once, attaches the card and records it" do
    with_worker do |client|
      expect(save(client)).to eq("brand" => "visa", "last4" => "4242", "id" => "card-1")
      expect(world.customer_id).to eq("cus_new")

      save(client)
      expect(world.count("StripeCreateCustomer")).to eq(1)
      expect(world.count("StripeAttachPaymentMethod")).to eq(2)
    end
  end

  it "fails with the card error when Stripe refuses the card, and records nothing" do
    world.declined = true
    with_worker do |client|
      expect { save(client) }.to raise_error(Temporalio::Error::WorkflowFailedError) { |e|
        expect(e.cause.cause.type).to eq("StripeCardError")
      }
      expect(world.count("CoreRecordSavedPaymentMethod")).to eq(0)
    end
  end

  it "detaches a removed card" do
    with_worker do |client|
      result = client.execute_workflow(described_class::RemoveCard, { "payment_method_id" => "pm_saved" },
                                       id: described_class::RemoveCard.workflow_id(SecureRandom.uuid),
                                       task_queue: Jwallet::Orchestrator::TASK_QUEUE)
      expect(result).to eq("detached" => true)
    end
  end
end
