# frozen_string_literal: true

require_relative "spec_helper"
require_relative "../lib/jwallet/orchestrator/workflows/refund_sweep"

# Stands in for RefundWorkflow (same type name) and records what it was given.
class RefundWorkflowProbe < Temporalio::Workflow::Definition
  workflow_name "RefundWorkflow"

  def execute(input) = input
end

RSpec.describe Jwallet::Orchestrator::Workflows::RefundSweep do
  let(:env) { TemporalEnv.env }
  let(:pending) do
    Array.new(2) do |i|
      { "refund_id" => SecureRandom.uuid, "payment_intent_id" => "pi_#{i}", "amount_minor" => 100 + i,
        "currency" => "USD", "reason" => "" }
    end
  end

  def run_sweeps(times)
    list = Temporalio::Activity::Definition::Info.new(name: "ListPendingCardRefunds") { |_input| pending }
    worker = Temporalio::Worker.new(client: env.client, task_queue: "core-#{SecureRandom.uuid}",
                                    workflows: [described_class, RefundWorkflowProbe], activities: [list])
    worker.run do
      Array.new(times) do
        result = env.client.execute_workflow(described_class, { "min_age_seconds" => 300 },
                                             id: "refund-sweep-#{SecureRandom.uuid}", task_queue: worker.task_queue)
        pending.each { |refund| env.client.workflow_handle("refund-#{refund['refund_id']}").result }
        result
      end
    end
  end

  it "starts one refund workflow per pending refund, and none again once they have run" do
    first, second = run_sweeps(2)

    expect(first).to eq("pending" => 2, "started" => 2)
    expect(second).to eq("pending" => 2, "started" => 0)
    result = env.client.workflow_handle("refund-#{pending.first['refund_id']}").result
    expect(result).to eq(pending.first)
  end
end
