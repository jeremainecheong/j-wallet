# frozen_string_literal: true

require "jwallet/orchestrator/funds"

RSpec.describe Jwallet::Orchestrator::Funds do
  let(:v1) { Jwallet::Core::V1 }
  let(:stub) { instance_double(Jwallet::Core::V1::FundsService::Stub) }

  around do |example|
    Jwallet::Orchestrator::Funds::CoreStub.funds = stub
    example.run
  ensure
    Jwallet::Orchestrator::Funds::CoreStub.funds = nil
  end

  def usd(amount) = v1::Money.new(amount_minor: amount, currency: "USD")

  describe described_class::RunReleases do
    let(:env) { Temporalio::Testing::ActivityEnvironment.new }

    it "asks core to run releases and returns the totals as a plain Hash" do
      allow(stub).to receive(:run_releases) do |request|
        expect(request).to have_attributes(currency: "USD", settle_delay_seconds: 86_400)
        v1::RunReleasesResponse.new(merchants_released: 2, released: usd(5_000), reserved: usd(500), holds_released: 1)
      end
      result = env.run(described_class.new, { "currency" => "USD", "settle_delay_seconds" => 86_400 })
      expect(result).to eq("merchants_released" => 2, "released_minor" => 5_000, "reserved_minor" => 500, "holds_released" => 1)
    end

    it "says where to go on when core ran out of time" do
      allow(stub).to receive(:run_releases) do |request|
        expect(request).to have_attributes(after_merchant_id: "m-1", max_seconds: 30)
        v1::RunReleasesResponse.new(merchants_released: 1, more: true, last_merchant_id: "m-2")
      end
      result = env.run(described_class.new, { "currency" => "USD", "settle_delay_seconds" => 0, "after" => "m-1" })
      expect(result).to include("merchants_released" => 1, "after" => "m-2")
    end

    it "makes core's refusals non-retryable" do
      allow(stub).to receive(:run_releases).and_raise(GRPC::InvalidArgument.new("currency is required"))
      expect { env.run(described_class.new, { "currency" => "", "settle_delay_seconds" => 0 }) }
        .to raise_error(Temporalio::Error::ApplicationError) { |e| expect(e).to have_attributes(type: "CoreRejected", non_retryable: true) }
    end
  end

  describe described_class::ReleaseWorkflow do
    # Stands in for the core activity under the same name, recording its input.
    def fake_activity(calls)
      Class.new(Temporalio::Activity::Definition) do
        activity_name "CoreRunFundReleases"
        define_method(:execute) do |input|
          calls << input
          totals = { "merchants_released" => 1, "released_minor" => 100, "reserved_minor" => 0, "holds_released" => 0 }
          input["after"] ? totals : totals.merge("after" => "m-1")
        end
      end
    end

    it "runs one release pass with the schedule's input, in as many calls as it takes" do
      calls = Queue.new
      env = TemporalEnv.env
      worker = Temporalio::Worker.new(client: env.client, task_queue: "test-#{SecureRandom.uuid}",
                                      workflows: [described_class], activities: [fake_activity(calls)])
      result = worker.run do
        env.client.execute_workflow(described_class, { "currency" => "USD", "settle_delay_seconds" => 60 },
                                    id: "fund-releases-spec-#{SecureRandom.uuid}", task_queue: worker.task_queue,
                                    execution_timeout: 60)
      end
      expect(result).to eq("merchants_released" => 2, "released_minor" => 200, "reserved_minor" => 0, "holds_released" => 0)
      expect(calls.pop).to eq("currency" => "USD", "settle_delay_seconds" => 60)
      expect(calls.pop).to eq("currency" => "USD", "settle_delay_seconds" => 60, "after" => "m-1")
    end
  end
end
