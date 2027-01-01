# frozen_string_literal: true

require "securerandom"
require "temporalio/client"
require "temporalio/testing"
require "temporalio/worker"
require_relative "../lib/jwallet/orchestrator/bank_accounts"

# Runs LinkBank against fake Stripe and core activities.
module BankAccountFakes
  World = Struct.new(:calls, :refused, :known_as) do
    def names = calls.map(&:first)
  end

  def self.fake(name, &)
    Class.new(Temporalio::Activity::Definition) do
      activity_name name
      define_method(:initialize) { |world| @world = world }
      define_method(:execute) do |input|
        @world.calls << [name, input]
        instance_exec(input, &)
      end
    end
  end

  SETUP = fake("CoreGetCardSetup") { |buyer_id| { "buyer_id" => buyer_id, "stripe_customer_id" => "cus_1" } }
  LINK = fake("StripeLinkBankAccount") do |_input|
    { "payment_method_id" => "pm_bank", "bank_name" => "Harbor Bank", "last4" => "6789", "account_type" => "checking",
      "fingerprint" => "fp_1" }
  end
  RECORD = fake("CoreRecordBankAccount") do |input|
    if @world.refused
      raise Temporalio::Error::ApplicationError.new("This account cannot be linked.", type: "CoreFailedPrecondition",
                                                                                      non_retryable: true)
    end
    { "id" => "bank-1", "stripe_payment_method_id" => @world.known_as || input["payment_method_id"] }
  end
  DETACH = fake("StripeDetachPaymentMethod") { |_input| { "detached" => true } }
end

RSpec.describe Jwallet::Orchestrator::Banks do
  let(:world) { BankAccountFakes::World.new([], false, nil) }
  let(:buyer_id) { SecureRandom.uuid }

  def with_client
    if ENV["TEMPORAL_ADDRESS"]
      return yield Temporalio::Client.connect(ENV.fetch("TEMPORAL_ADDRESS"), ENV.fetch("TEMPORAL_NAMESPACE", "default"))
    end

    Temporalio::Testing::WorkflowEnvironment.start_time_skipping { |env| yield env.client }
  end

  def link
    fakes = BankAccountFakes
    with_client do |client|
      core = Temporalio::Worker.new(client:, task_queue: Jwallet::Orchestrator::TASK_QUEUE,
                                    workflows: [described_class::LinkBank],
                                    activities: [fakes::SETUP, fakes::RECORD].map { it.new(world) })
      stripe = Temporalio::Worker.new(client:, task_queue: Jwallet::Orchestrator::STRIPE_TASK_QUEUE,
                                      activities: [fakes::LINK, fakes::DETACH].map { it.new(world) })
      Temporalio::Worker.run_all(core, stripe) do
        input = { "buyer_id" => buyer_id, "payment_method_id" => "pm_usBankAccount_success", "ip_address" => "203.0.113.1",
                  "user_agent" => "Safari" }
        client.execute_workflow("LinkBank", input, id: "link-bank-#{buyer_id}-#{SecureRandom.uuid}",
                                                   task_queue: Jwallet::Orchestrator::TASK_QUEUE)
      end
    end
  end

  it "records the buyer's agreement at Stripe, then the account in core" do
    expect(link).to include("id" => "bank-1")
    expect(world.names).to eq(%w[CoreGetCardSetup StripeLinkBankAccount CoreRecordBankAccount])
    expect(world.calls[1].last).to include("customer_id" => "cus_1", "ip_address" => "203.0.113.1", "user_agent" => "Safari")
    expect(world.calls[2].last).to include("buyer_id" => buyer_id, "fingerprint" => "fp_1", "last4" => "6789")
  end

  it "has Stripe forget an account core refuses" do
    world.refused = true
    expect { link }.to raise_error(Temporalio::Error::WorkflowFailedError) { |e|
      expect(e.cause.cause.type).to eq("CoreFailedPrecondition")
    }
    expect(world.calls.last).to eq(["StripeDetachPaymentMethod", { "payment_method_id" => "pm_bank" }])
  end

  it "keeps the first copy of an account linked twice" do
    world.known_as = "pm_older"
    expect(link).to include("stripe_payment_method_id" => "pm_older")
    expect(world.names.last).to eq("StripeDetachPaymentMethod")
  end

  describe described_class::RunBankTopupSweep do
    let(:client) { instance_double(Temporalio::Client, start_workflow: nil) }
    let(:v1) { Jwallet::Core::V1 }

    after { Jwallet::Orchestrator::Banks.stub = nil }

    it "starts a payment workflow for each automatic top-up core started" do
      attempt = v1::CardAttemptToRun.new(attempt_id: "a-1", kind: "topup", capture_method: "automatic",
                                         amount: v1::Money.new(amount_minor: 5_000, currency: "USD"),
                                         stripe_payment_method_id: "pm_bank", stripe_customer_id: "cus_1",
                                         payment_type: "us_bank_account", recurring: "RENEWAL",
                                         created_at: "2026-12-29T00:00:00Z")
      answer = v1::RunBankTopupSweepResponse.new(attempts: [attempt], collected: 2)
      Jwallet::Orchestrator::Banks.stub = instance_double(v1::BankTopupsService::Stub, run_bank_topup_sweep: answer)

      expect(described_class.new(client:).execute({})).to eq("started" => 1, "collected" => 2)
      expect(client).to have_received(:start_workflow).with(
        "PaymentWorkflow", hash_including("attempt_id" => "a-1", "payment_type" => "us_bank_account", "amount_minor" => 5_000,
                                          "recurring" => "RENEWAL"),
        hash_including(id: "card-payment-a-1")
      )
    end
  end
end
