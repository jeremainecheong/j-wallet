# frozen_string_literal: true

require "securerandom"
require "temporalio/testing"
require "temporalio/worker"
require_relative "../lib/jwallet/orchestrator"
require_relative "../lib/jwallet/orchestrator/workflows/ping"

RSpec.describe Jwallet::Orchestrator::Workflows::Ping do
  it "runs end to end in the time-skipping test server" do
    Temporalio::Testing::WorkflowEnvironment.start_time_skipping do |env|
      worker = Temporalio::Worker.new(
        client: env.client,
        task_queue: "test-#{SecureRandom.uuid}",
        workflows: [described_class],
        activities: [Jwallet::Orchestrator::Activities::Ping]
      )
      result = worker.run do
        env.client.execute_workflow(described_class, "jwallet", id: "wf-#{SecureRandom.uuid}", task_queue: worker.task_queue)
      end
      expect(result).to eq("pong: jwallet")
    end
  end
end
