# frozen_string_literal: true

require_relative "spec_helper"
require_relative "../lib/jwallet/orchestrator/workflows/card_payment_sweep"

RSpec.describe Jwallet::Orchestrator::Workflows::CardPaymentSweep do
  it "runs the sweep activity with the scheduled minimum age and returns its counts" do
    seen = Queue.new
    activity = Class.new(Temporalio::Activity::Definition) do
      activity_name "SweepCardPayments"
      define_method(:execute) do |input|
        seen << input
        { "found" => 1, "started" => 1, "signaled" => 0 }
      end
    end
    env = TemporalEnv.env
    worker = Temporalio::Worker.new(client: env.client, task_queue: "sweep-#{SecureRandom.uuid}",
                                    workflows: [described_class], activities: [activity])
    result = worker.run do
      env.client.execute_workflow(described_class, { "min_age_seconds" => 120 }, id: "sweep-#{SecureRandom.uuid}",
                                                                                 task_queue: worker.task_queue)
    end
    expect(result).to eq("found" => 1, "started" => 1, "signaled" => 0)
    expect(seen.pop).to eq("min_age_seconds" => 120)
  end
end
