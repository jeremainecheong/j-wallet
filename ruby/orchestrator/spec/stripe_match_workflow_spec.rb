# frozen_string_literal: true

require "jwallet/orchestrator/workflows/stripe_match"

RSpec.describe Jwallet::Orchestrator::Workflows::StripeMatch do
  def fake_activities(final, polls_before_done: 2)
    calls = Queue.new
    enqueue = Class.new(Temporalio::Activity::Definition) do
      activity_name "ReconEnqueue"
      define_method(:execute) do |run_type, key|
        calls << [run_type, key]
        "run-7"
      end
    end
    statuses = Array.new(polls_before_done) { { "status" => "CLAIMED", "error" => nil, "exceptions" => 0 } } << final
    status = Class.new(Temporalio::Activity::Definition) do
      activity_name "ReconStatus"
      define_method(:execute) { |_run_id| statuses.size > 1 ? statuses.shift : statuses.first }
    end
    [[enqueue, status], calls]
  end

  def run_workflow(activities)
    env = TemporalEnv.env
    worker = Temporalio::Worker.new(client: env.client, task_queue: "test-#{SecureRandom.uuid}",
                                    workflows: [described_class], activities:)
    worker.run do
      env.client.execute_workflow(described_class, id: "stripe-match-spec-#{SecureRandom.uuid}",
                                                   task_queue: worker.task_queue)
    end
  end

  it "queues one stripe_match run, waits for the Python worker, and reports the open findings" do
    activities, calls = fake_activities({ "status" => "DONE", "error" => nil, "exceptions" => 3 })
    expect(run_workflow(activities)).to eq("run_id" => "run-7", "exceptions" => 3, "clean" => false)
    run_type, key = calls.pop
    expect(run_type).to eq("stripe_match")
    expect(key).to start_with("stripe_match:stripe-match-spec-")
    expect(calls).to be_empty
  end

  it "fails the workflow when the run failed" do
    activities, = fake_activities({ "status" => "FAILED", "error" => "Stripe HTTP 401", "exceptions" => 0 })
    expect { run_workflow(activities) }.to raise_error(Temporalio::Error::WorkflowFailedError)
  end
end
