# frozen_string_literal: true

require_relative "spec_helper"
require_relative "../lib/jwallet/orchestrator/recovery"

RSpec.describe Jwallet::Orchestrator::Recovery do
  let(:db) { Jwallet::Orchestrator.db }
  let(:client) { instance_double(Temporalio::Client, start_workflow: nil, signal_with_start_workflow: nil) }
  let(:merchant_id) do
    SecureRandom.uuid.tap { insert(%i[onboarding merchants], id: it, name: "Recovery Shop") }
  end

  def insert((schema, table), row) = db[Sequel[schema][table]].insert(row)
  def ago(seconds) = Sequel.lit("now() - ?::INTERVAL", "#{seconds} seconds")

  def journal(reference_id)
    db[Sequel[:ledger][:journals]].returning(:id).insert(kind: "spec", reference_type: "spec", reference_id:).first[:id]
  end

  def new_order(intent: "AUTHORIZE")
    SecureRandom.uuid.tap { insert(%i[orders orders], id: it, merchant_id:, intent:, amount: 1_000, currency: "USD") }
  end

  # The database is shared with other specs and the stack, so a sweep finds
  # more than this example made. Returns {workflow id => [name, input, options]}
  # for every start it asked for.
  def sweep(kind, **input)
    starts = {}
    allow(client).to receive(:start_workflow) { |name, args, **options| starts[options[:id]] = [name, args, options] }
    allow(client).to receive(:signal_with_start_workflow) do |signal, payload, start_workflow_operation:|
      options = start_workflow_operation.options
      starts[options.id] = [options.workflow, options.args.first, signal, payload]
    end
    @counts = kind.new(db:, client:).execute({ "min_age_seconds" => 300 }.merge(input))
    starts
  end

  describe described_class::CardPayments, :db do
    def attempt(status, age: 600, kind: "ORDER", split: false, payment_intent: nil, method: "CARD")
      order_id = kind == "ORDER" ? new_order : nil
      SecureRandom.uuid.tap do |id|
        insert(%i[payments payment_attempts],
               id:, kind:, status:, method:, order_id:, funding_plan_id: split ? new_funding_plan(order_id) : nil,
               capture_method: "manual", amount: 1_000, currency: "USD", stripe_payment_method_id: "pm_card_visa",
               stripe_payment_intent_id: payment_intent, updated_at: ago(age), created_at: ago(age))
      end
    end

    def new_funding_plan(order_id)
      SecureRandom.uuid.tap do |id|
        insert(%i[orders funding_plans], id:, order_id:, buyer_id: SecureRandom.uuid, currency: "USD",
                                         card_amount: 1_000, stripe_payment_method_id: "pm_card_visa")
      end
    end

    it "picks up every attempt that has not ended, however old, and leaves recent and ended ones" do
      stuck = %w[PENDING UNKNOWN CAPTURE_REQUESTED CANCEL_REQUESTED].map { attempt(it) }
      stuck << attempt("PENDING", age: 60 * 24 * 3600)
      waiting = %w[REQUIRES_ACTION AUTHORIZED].map { attempt(it, age: 2 * 3600) }
      waiting << attempt("PROCESSING", age: 2 * 3600, kind: "TOPUP", method: "BANK")
      left_alone = [attempt("PENDING", age: 10), attempt("AUTHORIZED"), attempt("CAPTURED"), attempt("FAILED")]

      ids = sweep(described_class).keys

      expect(ids).to include(*(stuck + waiting).map { "card-payment-#{it}" })
      expect(ids & left_alone.map { "card-payment-#{it}" }).to be_empty
    end

    it "says so when it is a bank payment" do
      bank = attempt("PENDING", kind: "TOPUP", method: "BANK")
      card = attempt("PENDING")
      starts = sweep(described_class)
      expect(starts.fetch("card-payment-#{bank}")[1]["payment_type"]).to eq("us_bank_account")
      expect(starts.fetch("card-payment-#{card}")[1]).not_to have_key("payment_type")
    end

    it "tells the workflow how old the attempt is and which PaymentIntent it has" do
      intent = "pi_#{SecureRandom.hex(6)}"
      id = attempt("UNKNOWN", age: 7200, payment_intent: intent)

      name, input, options = sweep(described_class).fetch("card-payment-#{id}")

      expect(name).to eq("PaymentWorkflow")
      expect(input).to include("attempt_id" => id, "amount_minor" => 1_000, "capture_method" => "manual",
                               "payment_intent_id" => intent)
      expect(Time.iso8601(input["created_at"])).to be_within(60).of(Time.now - 7200)
      expect(options).to include(task_queue: "jwallet-core",
                                 id_reuse_policy: Temporalio::WorkflowIDReusePolicy::ALLOW_DUPLICATE)
    end

    it "repeats a capture or void the merchant asked for" do
      capture = attempt("CAPTURE_REQUESTED")
      cancel = attempt("CANCEL_REQUESTED")
      starts = sweep(described_class)
      expect(starts.fetch("card-payment-#{capture}").last(2)).to eq(["capture", {}])
      expect(starts.fetch("card-payment-#{cancel}").last(2)).to eq(["cancel", { "reason" => "requested_by_customer" }])
    end

    it "starts top-ups and funding plan card legs with the kind core hands edge_api" do
      kinds = { attempt("PENDING", kind: "TOPUP") => "topup", attempt("PENDING", split: true) => "capture",
                attempt("PENDING") => nil }
      starts = sweep(described_class)
      kinds.each { |id, kind| expect(starts.fetch("card-payment-#{id}")[1]["kind"]).to eq(kind) }
    end

    it "goes through all of them, more than one page" do
      stub_const("#{described_class}::PAGE", 2)
      ids = Array.new(5) { attempt("PENDING") }
      expect(sweep(described_class).keys).to include(*ids.map { "card-payment-#{it}" })
    end

    it "counts a workflow that is running as nothing to do" do
      attempt("PENDING")
      allow(client).to receive(:signal_with_start_workflow)
      allow(client).to receive(:start_workflow)
        .and_raise(Temporalio::Error::WorkflowAlreadyStartedError.new(workflow_id: "x", workflow_type: "PaymentWorkflow",
                                                                      run_id: "r"))
      counts = described_class.new(db:, client:).execute("min_age_seconds" => 300)
      expect(counts["found"]).to be > counts["resumed"]
    end
  end

  describe described_class::Refunds, :db do
    # A captured card payment as the capture flow records it, without the
    # ledger postings (the sweep never reads them).
    def card_payment
      order_id = new_order(intent: "CAPTURE")
      attempt_id, payment_id = Array.new(2) { SecureRandom.uuid }
      insert(%i[payments payment_attempts], id: attempt_id, order_id:, capture_method: "automatic", amount: 500,
                                            currency: "USD", stripe_payment_method_id: "pm", status: "CAPTURED")
      insert(%i[payments payments], id: payment_id, order_id:, method: "CARD", amount: 500, fee: 0, currency: "USD",
                                    status: "SUCCEEDED", journal_id: journal(payment_id), payment_attempt_id: attempt_id,
                                    stripe_payment_intent_id: "pi_#{attempt_id}")
      [payment_id, order_id]
    end

    def refund(status, age)
      SecureRandom.uuid.tap do |id|
        db.transaction do
          payment_id, order_id = card_payment
          insert(%i[payments refunds], id:, payment_id:, order_id:, amount: 200, currency: "USD", status:,
                                       journal_id: journal(id), created_at: ago(age),
                                       completed_at: status == "PENDING" ? nil : Sequel::CURRENT_TIMESTAMP)
        end
      end
    end

    it "picks up pending card refunds, however old" do
      stuck = [refund("PENDING", 600), refund("PENDING", 60 * 24 * 3600)]
      left_alone = [refund("PENDING", 10), refund("SUCCEEDED", 600)]
      starts = sweep(described_class)

      expect(starts.keys).to include(*stuck.map { "refund-#{it}" })
      expect(starts.keys & left_alone.map { "refund-#{it}" }).to be_empty
      expect(starts["refund-#{stuck.first}"].first(2))
        .to match(["RefundWorkflow", hash_including("refund_id" => stuck.first, "amount_minor" => 200, "currency" => "USD",
                                                    "payment_intent_id" => start_with("pi_"))])
    end
  end

  describe described_class::Payouts, :db do
    def payout(status, age: 600, workflow_id: "payout-#{SecureRandom.hex(6)}")
      SecureRandom.uuid.tap do |id|
        insert(%i[funds payouts], id:, merchant_id:, stripe_account_id: "acct_1", currency: "USD", amount: 900, status:,
                                  component_count: 1, journal_id: journal(id), workflow_id:, updated_at: ago(age))
      end
    end

    it "resumes unfinished payouts under the workflow id they were made with" do
      ours = payout("PENDING", workflow_id: "payout-m-1-USD-#{SecureRandom.hex(4)}")
      unnamed = payout("PENDING", workflow_id: nil)
      fresh = payout("PENDING", age: 10, workflow_id: "payout-fresh-#{SecureRandom.hex(4)}")
      starts = sweep(described_class)

      expect(starts.values.map { it[1] }).to include({ "payout_id" => ours }, { "payout_id" => unnamed })
      expect(starts.values.map { it[1] }).not_to include("payout_id" => fresh)
      expect(starts.find { |_, call| call[1]["payout_id"] == ours }.first).to start_with("payout-m-1-USD-")
      expect(starts).to have_key("payout-#{unnamed}")
    end
  end

  describe described_class::Disputes, :db do
    it "restarts the workflow of every open case" do
      open, closed = %w[NEEDS_RESPONSE LOST].map do |status|
        "dp_#{SecureRandom.hex(8)}".tap do |stripe_dispute_id|
          insert(%i[cases disputes], stripe_dispute_id:, stripe_charge_id: "ch_1", amount: 500, currency: "USD", status:,
                                     reason: "fraudulent", updated_at: ago(7200))
        end
      end
      starts = sweep(described_class)

      expect(starts.fetch("dispute-#{open}").first(2))
        .to match(["DisputeWorkflow", hash_including("stripe_dispute_id" => open)])
      expect(starts).not_to have_key("dispute-#{closed}")
    end
  end

  describe described_class::FundingPlans do
    it "asks core to end plans approved long enough ago" do
      stub = instance_double(Jwallet::Core::V1::FundingService::Stub)
      allow(stub).to receive(:expire_funding_plans)
        .with(Jwallet::Core::V1::ExpireFundingPlansRequest.new(older_than_seconds: 900))
        .and_return(Jwallet::Core::V1::ExpireFundingPlansResponse.new(expired: 3))
      expect(described_class.new(stub:).execute).to eq("found" => 3, "resumed" => 3)
    end
  end

  describe described_class::Rewards do
    it "keeps asking core until a page comes back short" do
      stub = instance_double(Jwallet::Core::V1::RewardsService::Stub)
      pages = [200, 200, 7].map { Jwallet::Core::V1::ExpireRewardsResponse.new(expired: it) }
      allow(stub).to receive(:expire_rewards).and_return(*pages)
      expect(described_class.new(stub:).execute).to eq("found" => 407, "resumed" => 407)
      expect(stub).to have_received(:expire_rewards).exactly(3).times
    end
  end

  describe described_class::ShopMessages do
    it "goes on from shop to shop until there are none left" do
      stub = instance_double(Jwallet::Core::V1::CustomersService::Stub)
      rounds = [[2, "a"], [0, "b"], [0, ""]].map do |sent, next_merchant_id|
        Jwallet::Core::V1::RunCustomerMessagesResponse.new(sent:, next_merchant_id:)
      end
      asked = []
      allow(stub).to receive(:run_customer_messages) { asked << it.after_merchant_id and rounds.shift }
      expect(described_class.new(stub:).execute).to eq("found" => 2, "resumed" => 2)
      expect(asked).to eq(["", "a", "b"])
    end
  end

  describe described_class::SweepWorkflow do
    # Runs the workflow with every sweep faked; the named one is refused.
    def run_sweeps(broken: nil)
      ran = []
      activities = described_class::SWEEPS.map do |name|
        Temporalio::Activity::Definition::Info.new(name:) do |_|
          ran << name
          raise Temporalio::Error::ApplicationError.new("no such table", non_retryable: true) if name == broken

          { "found" => 2, "resumed" => 1 }
        end
      end
      worker = Temporalio::Worker.new(client: TemporalEnv.env.client, task_queue: "core-#{SecureRandom.uuid}",
                                      workflows: [described_class], activities:)
      result = worker.run do
        TemporalEnv.env.client.execute_workflow(described_class, { "min_age_seconds" => 300 },
                                                id: "recovery-#{SecureRandom.uuid}", task_queue: worker.task_queue)
      rescue Temporalio::Error::WorkflowFailedError => e
        e.cause.message
      end
      [ran, result]
    end

    it "runs every sweep and reports what each found" do
      ran, result = run_sweeps
      expect(ran).to eq(described_class::SWEEPS)
      expect(result).to eq(described_class::SWEEPS.to_h { [it, { "found" => 2, "resumed" => 1 }] })
    end

    it "runs the others when one fails, and still shows the failure" do
      ran, result = run_sweeps(broken: "RecoverRefunds")
      expect(ran).to eq(described_class::SWEEPS)
      expect(result).to eq("RecoverRefunds: no such table")
    end
  end
end
