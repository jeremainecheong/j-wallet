# frozen_string_literal: true

require "securerandom"
require "temporalio/testing"
require "temporalio/worker"
require_relative "../lib/jwallet/orchestrator"
require_relative "../lib/jwallet/orchestrator/payouts"

# Fakes for core and Stripe, registered under the real activity names. Each
# call is recorded so the specs can check exactly what was sent where.
module PayoutFakes
  LOCK = Mutex.new
  CALLS = [] # rubocop:disable Style/MutableConstant
  CONFIG = {} # rubocop:disable Style/MutableConstant

  def self.reset(**config)
    LOCK.synchronize { CALLS.clear }
    CONFIG.replace(config)
  end

  def self.record(call) = LOCK.synchronize { CALLS << call }

  def self.calls = LOCK.synchronize { CALLS.dup }

  def self.fake(name, &)
    Class.new(Temporalio::Activity::Definition) do
      activity_name name
      define_method(:execute) do |input|
        PayoutFakes.record([name, input])
        instance_exec(input, &)
      end
    end
  end

  def self.payout(**fields)
    { "payout_id" => "11111111-1111-4111-8111-111111111111", "merchant_id" => "m-1", "stripe_account_id" => "acct_1",
      "amount_minor" => 4_500, "currency" => "USD", "status" => "PENDING", "stripe_transfer_id" => "", "stripe_payout_id" => "",
      "method" => CONFIG.fetch(:method, "STANDARD"), "bank_account_id" => "ba_1" }
      .merge(fields)
  end

  def self.reject(type, details = {})
    raise Temporalio::Error::ApplicationError.new("refused", details, type:, non_retryable: true)
  end

  CORE = [
    fake("CoreCreatePayout") { |_| CONFIG[:skip] ? { "skipped_reason" => "below the minimum" } : PayoutFakes.payout },
    fake("CoreDowngradePayout") do |_|
      sent = PayoutFakes.calls.any? { |name, _| name == "CoreRecordPayoutTransfer" }
      CONFIG[:method] = "STANDARD"
      PayoutFakes.payout(status: sent ? "TRANSFERRED" : "PENDING", stripe_transfer_id: sent ? "tr_1" : "")
    end,
    fake("CoreGetPayout") { |_| PayoutFakes.payout(**CONFIG.fetch(:payout)) },
    fake("CoreRecordPayoutTransfer") do |i|
      PayoutFakes.payout(status: "TRANSFERRED", stripe_transfer_id: i["stripe_transfer_id"])
    end,
    fake("CoreRecordPayoutSent") do |i|
      PayoutFakes.payout(status: "TRANSFERRED", stripe_transfer_id: "tr_1", stripe_payout_id: i["stripe_payout_id"])
    end,
    fake("CoreMarkPayoutPaid") do |i|
      PayoutFakes.payout(status: "PAID", stripe_transfer_id: "tr_1", stripe_payout_id: i["stripe_payout_id"])
    end,
    fake("CoreMarkPayoutFailed") do |_|
      PayoutFakes.payout(status: "FAILED", stripe_transfer_id: "tr_1", stripe_payout_id: "po_1")
    end,
    fake("CoreReleasePayout") { |_| PayoutFakes.payout(status: "RELEASED") },
    fake("CoreListDuePayouts") do |input|
      CONFIG.fetch(:due).sort.select { |id| id > input["after"].to_s }.first(input.fetch("limit"))
    end
  ].freeze

  STRIPE = [
    fake("StripeCreateTransfer") do |_|
      refused = CONFIG[:reject_transfer]
      refused = PayoutFakes.calls.count { |name, _| name == "StripeCreateTransfer" } <= refused if refused.is_a?(Integer)
      PayoutFakes.reject(CONFIG.fetch(:reject_type, "StripeInvalidRequest"), CONFIG[:reject_details] || {}) if refused
      { "id" => "tr_1" }
    end,
    fake("StripeCreatePayout") do |i|
      PayoutFakes.reject(CONFIG[:reject_payout]) if CONFIG[:reject_payout]
      if i["method"] == "instant"
        PayoutFakes.reject("StripeInvalidRequest", { "code" => "instant_payouts_unsupported" }) if CONFIG[:reject_instant]
        next { "id" => "po_fast", "status" => "pending", "arrival_date" => 1_900_000_000 }
      end
      { "id" => "po_1", "status" => CONFIG.fetch(:created_status, "pending") }
    end,
    fake("StripeRetrievePayout") do |i|
      { "id" => i["stripe_payout_id"], "status" => CONFIG.fetch(:retrieved_status, "pending") }
    end,
    fake("StripeCreateTransferReversal") { |_| { "id" => "trr_1" } }
  ].freeze
end

RSpec.describe Jwallet::Orchestrator::Payouts::PayoutWorkflow do
  let(:input) { { "merchant_id" => "m-1", "currency" => "USD", "minimum_minor" => 100 } }

  # Runs a core worker and a Stripe worker in the time-skipping test server.
  # The block gets the started workflow handle and returns the result.
  def run_payout(workflow: described_class, args: input, **config)
    PayoutFakes.reset(**config)
    Temporalio::Testing::WorkflowEnvironment.start_time_skipping do |env|
      queue = "test-#{SecureRandom.uuid}"
      core = Temporalio::Worker.new(client: env.client, task_queue: queue, workflows: Jwallet::Orchestrator::Payouts::WORKFLOWS,
                                    activities: PayoutFakes::CORE)
      stripe = Temporalio::Worker.new(client: env.client, task_queue: Jwallet::Orchestrator::STRIPE_TASK_QUEUE,
                                      activities: PayoutFakes::STRIPE)
      Temporalio::Worker.run_all(core, stripe) do
        handle = env.client.start_workflow(workflow, args, id: "wf-#{SecureRandom.uuid}", task_queue: queue)
        yield handle if block_given?
        handle.result
      end
    end
  end

  def called = PayoutFakes.calls.map(&:first)

  def stripe_event(type, **object) = { "type" => type, "object_id" => "po_1", "object" => { "id" => "po_1", **object } }

  it "transfers, pays out and settles on payout.paid evidence" do
    result = run_payout { |h| h.signal("stripe_event", stripe_event("payout.paid")) }

    expect(result).to include("status" => "PAID")
    expect(called).to eq(%w[CoreCreatePayout StripeCreateTransfer CoreRecordPayoutTransfer StripeCreatePayout
                            CoreRecordPayoutSent CoreMarkPayoutPaid])
  end

  it "uses its own workflow id as core's idempotency key and passes it to Stripe as the routing reference" do
    run_payout { |h| h.signal("stripe_event", stripe_event("payout.paid")) }
    calls = PayoutFakes.calls.to_h
    expect(calls["StripeCreateTransfer"]["workflow_id"]).to eq(calls["CoreCreatePayout"]["key"])
    expect(calls["StripeCreateTransfer"]).to include("payout_id" => PayoutFakes.payout["payout_id"], "amount_minor" => 4_500,
                                                     "stripe_account_id" => "acct_1")
  end

  it "releases without a reversal when Stripe refuses the transfer" do
    result = run_payout(reject_transfer: true)

    expect(result).to include("status" => "RELEASED", "reason" => "StripeInvalidRequest",
                              "failure_code" => "stripe_invalid_request")
    expect(called).to eq(%w[CoreCreatePayout StripeCreateTransfer CoreMarkPayoutFailed CoreReleasePayout])
  end

  it "records Stripe's error code when it refuses the transfer" do
    result = run_payout(reject_transfer: true, reject_details: { "code" => "insufficient_capabilities_for_transfer" })

    expect(result).to include("failure_code" => "insufficient_capabilities_for_transfer")
    expect(PayoutFakes.calls.to_h["CoreMarkPayoutFailed"]).to include("failure_code" => "insufficient_capabilities_for_transfer")
  end

  # An earlier try may have gone through and only its answer been lost. Found while writing proofs/Payouts.tla.
  %w[StripeAuthentication StripePermission].each do |locked_out|
    it "keeps the money where it is when Stripe does not let us in (#{locked_out})" do
      expect { run_payout(reject_transfer: true, reject_type: locked_out) }.to raise_error(Temporalio::Error::WorkflowFailedError)
      expect(called).to eq(%w[CoreCreatePayout StripeCreateTransfer])

      expect { run_payout(reject_payout: locked_out) }.to raise_error(Temporalio::Error::WorkflowFailedError)
      expect(called).to eq(%w[CoreCreatePayout StripeCreateTransfer CoreRecordPayoutTransfer StripeCreatePayout])
    end
  end

  it "waits for the platform's Stripe balance to fill instead of failing the payout" do
    result = run_payout(reject_transfer: 2, reject_details: { "code" => "balance_insufficient" }) do |h|
      h.signal("stripe_event", stripe_event("payout.paid"))
    end

    expect(result).to include("status" => "PAID")
    transfers = PayoutFakes.calls.filter_map { |name, i| i["ask"] if name == "StripeCreateTransfer" }
    expect(transfers).to eq([2, 3])
    expect(called).not_to include("CoreMarkPayoutFailed")
  end

  it "gives the money back when the platform's Stripe balance stays short" do
    result = run_payout(args: input.merge("funds_wait" => 0), reject_transfer: true,
                        reject_details: { "code" => "balance_insufficient" })

    expect(result).to include("status" => "RELEASED", "failure_code" => "balance_insufficient")
  end

  it "marks failed, reverses the transfer and releases on payout.failed" do
    result = run_payout { |h| h.signal("stripe_event", stripe_event("payout.failed", failure_code: "account_closed")) }

    expect(result).to include("status" => "RELEASED", "failure_code" => "account_closed")
    expect(called.last(3)).to eq(%w[CoreMarkPayoutFailed StripeCreateTransferReversal CoreReleasePayout])
  end

  it "asks Stripe on a timer when no webhook arrives, and settles only on its answer" do
    result = run_payout(retrieved_status: "paid")

    expect(result).to include("status" => "PAID")
    expect(called).to include("StripeRetrievePayout")
    expect(called).not_to include("CoreMarkPayoutFailed")
  end

  it "handles a payout that fails after it was paid" do
    result = run_payout do |h|
      h.signal("stripe_event", stripe_event("payout.paid"))
      sleep 0.05 until h.query("state")["status"] == "PAID"
      h.signal("stripe_event", stripe_event("payout.failed", failure_code: "could_not_process"))
    end

    expect(result).to include("status" => "RELEASED", "failure_code" => "could_not_process")
    expect(called).to include("CoreMarkPayoutPaid", "CoreMarkPayoutFailed", "StripeCreateTransferReversal")
  end

  describe "an instant payout" do
    let(:input) { { "payout_id" => PayoutFakes.payout["payout_id"] } }

    def instant(**config, &) = run_payout(method: "INSTANT", payout: {}, **config, &)
    def sent = PayoutFakes.calls.filter_map { |name, i| i["method"] if name == "StripeCreatePayout" }
    def fast(type, **object) = stripe_event(type, **object).merge("object_id" => "po_fast")

    it "asks Stripe for an instant payout to the promised account and settles when it lands" do
      result = instant { |h| h.signal("stripe_event", fast("payout.paid")) }

      expect(result).to include("status" => "PAID")
      expect(PayoutFakes.calls.to_h["StripeCreatePayout"]).to include("method" => "instant", "bank_account_id" => "ba_1")
      expect(PayoutFakes.calls.to_h["CoreRecordPayoutSent"]).to include("arrival_date" => 1_900_000_000)
      expect(called).not_to include("CoreDowngradePayout")
    end

    it "carries on the standard way when Stripe refuses it" do
      result = instant(reject_instant: true) { |h| h.signal("stripe_event", stripe_event("payout.paid")) }

      expect(result).to include("status" => "PAID")
      expect(sent).to eq(%w[instant standard])
      expect(PayoutFakes.calls.to_h["CoreDowngradePayout"]).to include("failure_code" => "instant_payouts_unsupported",
                                                                       "stripe_payout_id" => "")
      expect(called).not_to include("CoreMarkPayoutFailed", "StripeCreateTransferReversal")
    end

    it "carries on the standard way when the bank does not take it, without moving the money twice" do
      result = instant do |h|
        h.signal("stripe_event", fast("payout.failed", failure_code: "could_not_process"))
        h.signal("stripe_event", stripe_event("payout.paid"))
      end

      expect(result).to include("status" => "PAID")
      expect(sent).to eq(%w[instant standard])
      expect(PayoutFakes.calls.to_h["CoreDowngradePayout"]).to include("stripe_payout_id" => "po_fast")
      expect(called.count("StripeCreateTransfer")).to eq(1)
    end

    it "gives the money back when the bank account itself is the problem" do
      result = instant { |h| h.signal("stripe_event", fast("payout.failed", failure_code: "account_closed")) }

      expect(result).to include("status" => "RELEASED", "failure_code" => "account_closed")
      expect(sent).to eq(%w[instant])
      expect(called).not_to include("CoreDowngradePayout")
    end

    it "charges nothing when the platform's own balance has to fill first" do
      result = instant(reject_transfer: 1, reject_details: { "code" => "balance_insufficient" }) do |h|
        h.signal("stripe_event", stripe_event("payout.paid"))
      end

      expect(result).to include("status" => "PAID")
      expect(sent).to eq(%w[standard])
      expect(called.first(4)).to eq(%w[CoreGetPayout StripeCreateTransfer CoreDowngradePayout StripeCreateTransfer])
    end
  end

  it "ignores events for other objects and never sends a second transfer or payout" do
    run_payout do |h|
      h.signal("stripe_event", { "type" => "payout.failed", "object_id" => "po_other", "object" => {} })
      h.signal("stripe_event", stripe_event("payout.paid"))
    end
    expect(called.count("StripeCreateTransfer")).to eq(1)
    expect(called.count("StripeCreatePayout")).to eq(1)
    expect(called).not_to include("CoreMarkPayoutFailed")
  end

  it "skips when core has nothing to pay" do
    expect(run_payout(skip: true)).to include("status" => "SKIPPED", "reason" => "below the minimum")
    expect(called).to eq(["CoreCreatePayout"])
  end

  # Started with a payout_id, by the recovery sweep or a late payout.failed.
  describe "resuming a payout whose workflow is gone" do
    let(:resume) { { "payout_id" => PayoutFakes.payout["payout_id"] } }

    def resumed(status, **fields) = { args: resume, payout: { status:, **fields } }

    it "sends the transfer that a PENDING payout is still waiting for" do
      result = run_payout(**resumed("PENDING"), created_status: "paid") do |h|
        sleep 0.05 until h.query("state")["status"] == "PAID"
        h.signal("stripe_event", stripe_event("payout.failed", failure_code: "account_closed"))
      end
      expect(result).to include("status" => "RELEASED")
      expect(called.first(4)).to eq(%w[CoreGetPayout StripeCreateTransfer CoreRecordPayoutTransfer StripeCreatePayout])
    end

    it "reads the Stripe payout core already knows and never creates another" do
      result = run_payout(**resumed("TRANSFERRED", stripe_transfer_id: "tr_1", stripe_payout_id: "po_1"),
                          retrieved_status: "canceled")
      expect(result).to include("status" => "RELEASED", "failure_code" => "canceled")
      expect(called).to eq(%w[CoreGetPayout StripeRetrievePayout CoreRecordPayoutSent CoreMarkPayoutFailed
                              StripeCreateTransferReversal CoreReleasePayout])
    end

    it "brings back the money of a FAILED payout" do
      result = run_payout(**resumed("FAILED", stripe_transfer_id: "tr_1", failure_code: "account_closed"))
      expect(result).to include("status" => "RELEASED", "failure_code" => "account_closed")
      expect(called).to eq(%w[CoreGetPayout StripeCreateTransferReversal CoreReleasePayout])
    end

    it "needs no reversal when the transfer never happened" do
      run_payout(**resumed("FAILED", failure_code: "balance_insufficient"))
      expect(called).to eq(%w[CoreGetPayout CoreReleasePayout])
    end

    it "leaves a RELEASED payout alone" do
      expect(run_payout(**resumed("RELEASED"))).to include("status" => "RELEASED")
      expect(called).to eq(["CoreGetPayout"])
    end
  end

  describe Jwallet::Orchestrator::Payouts::PayoutScheduleWorkflow do
    it "starts one payout workflow per due merchant" do
      due = Array.new(2) { SecureRandom.uuid }
      result = run_payout(workflow: described_class, args: { "currency" => "USD" }, skip: true, due:)
      expect(result).to eq("due" => 2, "started" => 2)
      expect(PayoutFakes.calls.first.last).to include("date" => /\A\d{4}-\d{2}-\d{2}\z/)
    end

    it "starts them a page at a time, each page in a run of its own" do
      stub_const("#{described_class}::PAGE", 2)
      due = Array.new(5) { SecureRandom.uuid }
      result = run_payout(workflow: described_class, args: { "currency" => "USD" }, skip: true, due:)
      expect(result).to eq("due" => 5, "started" => 5)
      expect(called.count("CoreListDuePayouts")).to eq(3)
    end
  end
end
