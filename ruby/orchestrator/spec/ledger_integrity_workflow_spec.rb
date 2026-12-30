# frozen_string_literal: true

require "jwallet/orchestrator/workflows/ledger_integrity"

RSpec.describe Jwallet::Orchestrator::Workflows::LedgerIntegrity do
  # Stand-ins for the database activities: the run is queued, reported
  # in progress a few times while the Python worker "works", then finished.
  def fake_activities(final, polls_before_done: 3)
    calls = Queue.new
    enqueue = Class.new(Temporalio::Activity::Definition) do
      activity_name "ReconEnqueue"
      define_method(:execute) do |run_type, key|
        calls << [run_type, key]
        "run-1"
      end
    end
    statuses = Array.new(polls_before_done) { { "status" => "CLAIMED", "error" => nil, "exceptions" => 0 } } << final
    status = Class.new(Temporalio::Activity::Definition) do
      activity_name "ReconStatus"
      define_method(:execute) { |_run_id| statuses.size > 1 ? statuses.shift : statuses.first }
    end
    [[enqueue, status], calls]
  end

  def run_workflow(activities, *)
    env = TemporalEnv.env
    worker = Temporalio::Worker.new(client: env.client, task_queue: "test-#{SecureRandom.uuid}",
                                    workflows: [described_class], activities:)
    worker.run do
      env.client.execute_workflow(described_class, *, id: "ledger-integrity-spec-#{SecureRandom.uuid}",
                                                      task_queue: worker.task_queue)
    end
  end

  it "queues one run, polls until the Python worker finishes, and reports the findings" do
    activities, calls = fake_activities({ "status" => "DONE", "error" => nil, "exceptions" => 2 })
    expect(run_workflow(activities)).to eq("run_id" => "run-1", "exceptions" => 2, "clean" => false)
    run_type, key = calls.pop
    expect(run_type).to eq("ledger_integrity")
    expect(key).to start_with("ledger_integrity:ledger-integrity-spec-")
    expect(calls).to be_empty
  end

  it "asks for the check of the sealed log when told to" do
    activities, calls = fake_activities({ "status" => "DONE", "error" => nil, "exceptions" => 0 }, polls_before_done: 0)
    expect(run_workflow(activities, "ledger_log")).to include("clean" => true)
    expect(calls.pop).to match(["ledger_log", start_with("ledger_log:")])
  end

  it "fails the workflow when the run failed" do
    activities, = fake_activities({ "status" => "FAILED", "error" => "boom", "exceptions" => 0 })
    expect { run_workflow(activities) }.to raise_error(Temporalio::Error::WorkflowFailedError)
  end
end
