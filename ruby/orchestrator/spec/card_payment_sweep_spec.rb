# frozen_string_literal: true

require_relative "spec_helper"
require_relative "../lib/jwallet/orchestrator/activities/card_payment_sweep"

RSpec.describe Jwallet::Orchestrator::Activities::SweepCardPayments, :db do
  let(:db) { Jwallet::Orchestrator.db }
  let(:client) { instance_double(Temporalio::Client, start_workflow: nil, signal_with_start_workflow: nil) }
  let(:sweep) { described_class.new(db:, client:) }

  let(:merchant_id) do
    SecureRandom.uuid.tap { db[Sequel[:onboarding][:merchants]].insert(id: it, name: "Sweep Shop") }
  end

  # Each attempt gets its own order: at most one live attempt per order.
  def new_order
    SecureRandom.uuid.tap do |id|
      db[Sequel[:orders][:orders]].insert(id:, merchant_id:, intent: "AUTHORIZE", amount: 1_000, currency: "USD")
    end
  end

  def new_funding_plan(order_id)
    SecureRandom.uuid.tap do |id|
      db[Sequel[:orders][:funding_plans]].insert(id:, order_id:, buyer_id: SecureRandom.uuid, currency: "USD",
                                                 card_amount: 1_000, stripe_payment_method_id: "pm_card_visa")
    end
  end

  def ago(seconds) = Sequel.lit("now() - ?::INTERVAL", "#{seconds} seconds")

  def attempt(status, age: 600, kind: "ORDER", split: false)
    id = SecureRandom.uuid
    order_id = kind == "ORDER" ? new_order : nil
    funding_plan_id = split ? new_funding_plan(order_id) : nil
    db[described_class::ATTEMPTS].insert(
      id:, kind:, status:, funding_plan_id:, order_id:,
      capture_method: "manual", amount: 1_000, currency: "USD",
      stripe_payment_method_id: "pm_card_visa", updated_at: ago(age), created_at: ago(age)
    )
    id
  end

  def swept_ids = sweep.stale(300).map { it[:id] }

  it "finds only stuck attempts in states that need a workflow" do
    stuck = %w[PENDING UNKNOWN CAPTURE_REQUESTED CANCEL_REQUESTED].map { attempt(it) }
    fresh = attempt("PENDING", age: 10)
    waiting = attempt("AUTHORIZED")
    done = attempt("CAPTURED")
    topup = attempt("PENDING", kind: "TOPUP")
    split = attempt("PENDING", split: true)
    ancient = attempt("PENDING", age: 8 * 24 * 3600)

    expect(swept_ids).to include(*stuck, topup, split)
    expect(swept_ids).not_to include(fresh, waiting, done, ancient)
  end

  it "starts PENDING attempts and re-signals requested captures, never creating attempts" do
    db[described_class::ATTEMPTS].where(status: described_class::STALE).update(status: "CANCELED") # isolate from other examples
    pending = attempt("PENDING")
    capture = attempt("CAPTURE_REQUESTED")

    expect(sweep.execute("min_age_seconds" => 300)).to eq("found" => 2, "started" => 1, "signaled" => 1)
    expect(client).to have_received(:start_workflow).with(
      "PaymentWorkflow", hash_including("attempt_id" => pending, "amount_minor" => 1_000, "capture_method" => "manual"),
      id: "card-payment-#{pending}", task_queue: "jwallet-core",
      id_reuse_policy: Temporalio::WorkflowIDReusePolicy::ALLOW_DUPLICATE_FAILED_ONLY
    )
    expect(client).to have_received(:signal_with_start_workflow) do |name, payload, start_workflow_operation:|
      expect([name, payload]).to eq(["capture", {}])
      expect(start_workflow_operation.options.id).to eq("card-payment-#{capture}")
    end
  end

  it "starts top-ups and funding plan card legs with the kind core hands edge_api" do
    db[described_class::ATTEMPTS].where(status: described_class::STALE).update(status: "CANCELED")
    topup = attempt("PENDING", kind: "TOPUP")
    split = attempt("UNKNOWN", split: true)
    order = attempt("PENDING")

    expect(sweep.execute("min_age_seconds" => 300)).to eq("found" => 3, "started" => 3, "signaled" => 0)
    inputs = {}
    expect(client).to have_received(:start_workflow).exactly(3).times do |_, input, **|
      inputs[input["attempt_id"]] = input
    end
    expect(inputs[topup]).to include("kind" => "topup", "order_id" => nil)
    expect(inputs[split]).to include("kind" => "capture")
    expect(inputs[order]).not_to have_key("kind")
  end

  it "counts a running workflow as nothing to do" do
    db[described_class::ATTEMPTS].where(status: described_class::STALE).update(status: "CANCELED")
    attempt("PENDING")
    allow(client).to receive(:start_workflow)
      .and_raise(Temporalio::Error::WorkflowAlreadyStartedError.new(workflow_id: "x", workflow_type: "PaymentWorkflow",
                                                                    run_id: "r"))
    expect(sweep.execute("min_age_seconds" => 300)).to eq("found" => 1, "started" => 0, "signaled" => 0)
  end
end
