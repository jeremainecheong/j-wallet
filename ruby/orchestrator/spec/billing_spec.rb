# frozen_string_literal: true

require "temporalio/client"
require_relative "spec_helper"
require_relative "../lib/jwallet/orchestrator/billing"
require_relative "../lib/jwallet/orchestrator/schedules"
require_relative "../lib/jwallet/orchestrator/workflows/stripe_event"

# Core and Stripe activities that answer from a Hash of name => value or proc
# and note what they were asked.
class BillingWorld
  NAMES = { core: %w[CoreGetPlanChange CoreGetBillingRefs CoreRecordBillingCustomer CoreRecordCheckoutSession
                     CoreApplySubscriptionSnapshot CoreApplyInvoiceSnapshot CoreListUsageCharges CoreRecordUsageCharge
                     CoreListAccountsToSync CoreRollUpUsage MarkStripeEventApplied],
            stripe: %w[StripeEnsurePlanPrice StripeCreateBillingCustomer StripeCreateCheckoutSession StripeCreatePortalSession
                       StripeRetrieveCheckoutSession StripeCloseCheckoutSession StripeRetrieveSubscription
                       StripeUpdateSubscription StripeBillUsage StripeRetrieveInvoice] }.freeze

  attr_reader :calls, :answers

  def initialize(answers)
    @answers = answers
    @calls = []
  end

  def names = calls.map(&:first)
  def input(name) = calls.assoc(name)&.last

  def activities(side)
    world = self
    NAMES.fetch(side).map do |name|
      Class.new(Temporalio::Activity::Definition) do
        activity_name name
        define_method(:execute) do |*input|
          world.calls << [name, input.first]
          answer = world.answers[name]
          answer.respond_to?(:call) ? answer.call(input.first) : answer
        end
      end
    end
  end
end

RSpec.describe Jwallet::Orchestrator::Billing do
  let(:account_id) { SecureRandom.uuid }
  let(:plan) { { "code" => "growth", "lookup_key" => "jwallet_growth_v1" } }
  let(:scale) { { "code" => "scale", "lookup_key" => "jwallet_scale_v1" } }
  let(:change) do
    { "kind" => "checkout", "account_id" => account_id, "plan" => plan, "current_plan" => { "code" => "starter" },
      "name" => "Corner Bakery", "stripe_customer_id" => nil, "stripe_subscription_id" => nil, "checkout_session_id" => nil }
  end
  let(:read) do
    { "snapshot" => { "id" => "sub_1", "status" => "active" }, "observed_at" => "2026-12-29T00:00:00Z",
      "invoice_id" => "in_1", "draft_invoice_id" => nil }
  end
  let(:state) { { "account_id" => account_id, "has_usage_to_bill" => false } }
  let(:world) do
    BillingWorld.new(
      "CoreGetPlanChange" => ->(_) { change }, "CoreRecordBillingCustomer" => ->(i) { i["stripe_customer_id"] },
      "CoreApplySubscriptionSnapshot" => ->(_) { state }, "CoreApplyInvoiceSnapshot" => account_id,
      "CoreGetBillingRefs" => { "account_id" => account_id, "stripe_subscription_id" => "sub_1" },
      "StripeEnsurePlanPrice" => ->(i) { { "price_id" => "price_#{i['code']}" } },
      "StripeCreateBillingCustomer" => { "customer_id" => "cus_1" },
      "StripeCreateCheckoutSession" => { "id" => "cs_1", "url" => "https://stripe.test/cs_1" },
      "StripeRetrieveSubscription" => ->(_) { read }, "StripeUpdateSubscription" => ->(_) { read },
      "StripeBillUsage" => { "invoice_item_id" => "ii_1" },
      "StripeRetrieveInvoice" => { "snapshot" => { "id" => "in_1" }, "observed_at" => "2026-12-29T00:00:00Z" }
    )
  end

  # The time-skipping test server, or a running Temporal at TEMPORAL_ADDRESS
  # where it cannot be downloaded.
  def client
    @client ||= if ENV["TEMPORAL_ADDRESS"]
                  Temporalio::Client.connect(ENV.fetch("TEMPORAL_ADDRESS"), ENV.fetch("TEMPORAL_NAMESPACE", "default"))
                else
                  TemporalEnv.env.client
                end
  end

  def run(workflow, *, id: SecureRandom.uuid)
    core = Temporalio::Worker.new(client:, task_queue: Jwallet::Orchestrator::TASK_QUEUE, activities: world.activities(:core),
                                  workflows: [*described_class::WORKFLOWS, Jwallet::Orchestrator::Workflows::StripeEvent])
    stripe = Temporalio::Worker.new(client:, task_queue: Jwallet::Orchestrator::STRIPE_TASK_QUEUE,
                                    activities: world.activities(:stripe))
    Temporalio::Worker.run_all(core, stripe) do
      client.execute_workflow(workflow, *, id:, task_queue: Jwallet::Orchestrator::TASK_QUEUE)
    end
  end

  def change_plan
    run(described_class::ChangePlan,
        { "account_id" => account_id, "plan_code" => "growth", "return_url" => "http://app.test/billing" })
  end

  def deliver(type, object)
    event = { "stripe_event_id" => "evt_#{SecureRandom.hex(4)}", "type" => type, "object_id" => object["id"], "object" => object }
    run(Jwallet::Orchestrator::Workflows::StripeEvent, event)
  end

  describe "changing plan" do
    it "sends a new customer to Stripe's page and remembers the session" do
      expect(change_plan).to eq("status" => "redirect", "url" => "https://stripe.test/cs_1")
      expect(world.input("StripeCreateCheckoutSession"))
        .to include("customer_id" => "cus_1", "price_id" => "price_growth", "cancel_url" => "http://app.test/billing",
                    "success_url" => "http://app.test/billing?checkout=success",
                    "idempotency_key" => start_with("jwallet-billing-"))
      expect(world.input("CoreRecordCheckoutSession")).to eq("account_id" => account_id, "checkout_session_id" => "cs_1")
    end

    it "closes a page left open before opening another" do
      change.merge!("checkout_session_id" => "cs_old", "stripe_customer_id" => "cus_1")
      world.answers["StripeCloseCheckoutSession"] = { "status" => "expired", "subscription_id" => nil }
      expect(change_plan["status"]).to eq("redirect")
      expect(world.names).not_to include("StripeCreateBillingCustomer")
    end

    it "does not subscribe twice when the open page turns out to be paid" do
      change["checkout_session_id"] = "cs_old"
      world.answers["StripeCloseCheckoutSession"] = { "status" => "complete", "subscription_id" => "sub_1" }
      world.answers["CoreApplySubscriptionSnapshot"] = lambda do |_|
        change["kind"] = "none"
        state
      end
      expect(change_plan).to eq("status" => "unchanged")
      expect(world.names).not_to include("StripeCreateCheckoutSession")
    end

    it "upgrades from the price in force, even when a downgrade was waiting, and applies the paid invoice" do
      change.merge!("kind" => "upgrade", "plan" => scale, "current_plan" => plan, "stripe_subscription_id" => "sub_1",
                    "has_pending_change" => true)
      expect(change_plan).to eq("status" => "changed")
      expect(world.input("StripeUpdateSubscription"))
        .to include("change" => "upgrade", "price_id" => "price_scale", "current_price_id" => "price_growth")
      expect(world.names.last).to eq("CoreApplyInvoiceSnapshot")
    end

    it "cancels without a price" do
      change.merge!("kind" => "cancel", "stripe_subscription_id" => "sub_1")
      change_plan
      expect(world.input("StripeUpdateSubscription").slice("change", "price_id")).to eq("change" => "cancel")
    end

    it "fails with Stripe's reason when the card is refused, telling core nothing" do
      change.merge!("kind" => "upgrade", "stripe_subscription_id" => "sub_1")
      world.answers["StripeUpdateSubscription"] = lambda do |_|
        raise Temporalio::Error::ApplicationError.new("Your card was declined.", type: "StripeCardError", non_retryable: true)
      end
      expect { change_plan }.to raise_error(Temporalio::Error::WorkflowFailedError) { |e|
        expect([e.cause.cause.type, e.cause.cause.message]).to eq(["StripeCardError", "Your card was declined."])
      }
      expect(world.names).not_to include("CoreApplySubscriptionSnapshot")
    end
  end

  describe "syncing" do
    let(:charge) { { "period_id" => "p1", "amount" => 250 } }

    it "puts a finished period's usage on the draft invoice" do
      state["has_usage_to_bill"] = true
      read["draft_invoice_id"] = "in_1"
      world.answers["CoreListUsageCharges"] = [charge]
      run(described_class::Sync, account_id)
      expect(world.input("StripeBillUsage")).to eq(charge.merge("draft_invoice_id" => "in_1", "subscription_live" => true))
      expect(world.input("CoreRecordUsageCharge")).to eq("period_id" => "p1", "stripe_invoice_item_id" => "ii_1")
    end

    it "finds the subscription of a page just paid" do
      world.answers["CoreGetBillingRefs"] = { "checkout_session_id" => "cs_1" }
      world.answers["StripeRetrieveCheckoutSession"] = { "status" => "complete", "subscription_id" => "sub_9" }
      run(described_class::Sync, account_id)
      expect(world.input("StripeRetrieveSubscription")).to eq("subscription_id" => "sub_9")
    end

    it "bills what is left after the subscription ended" do
      world.answers["CoreGetBillingRefs"] = { "account_id" => account_id }
      world.answers["CoreListUsageCharges"] = [charge]
      run(described_class::Sync, account_id)
      expect(world.input("StripeBillUsage")).to include("draft_invoice_id" => nil, "subscription_live" => false)
    end

    it "sweeps every account, past one that fails" do
      other = SecureRandom.uuid
      world.answers["CoreRollUpUsage"] = 7
      world.answers["CoreListAccountsToSync"] = [other, account_id]
      world.answers["CoreGetBillingRefs"] = lambda do |id|
        raise Temporalio::Error::ApplicationError.new("gone", non_retryable: true) if id == other

        { "account_id" => id, "stripe_subscription_id" => "sub_1" }
      end
      expect(run(described_class::Sweep)).to eq("usage" => 7, "synced" => 1)
    end
  end

  describe "Stripe's events" do
    it "reads the subscription or invoice again" do
      deliver("customer.subscription.updated", { "id" => "sub_1", "object" => "subscription" })
      deliver("checkout.session.completed", { "id" => "cs_1", "object" => "checkout.session", "subscription" => "sub_2" })
      read = world.calls.filter_map { |name, input| input["subscription_id"] if name == "StripeRetrieveSubscription" }
      expect(read).to eq(%w[sub_1 sub_2])
      deliver("invoice.paid", { "id" => "in_7", "object" => "invoice" })
      expect(world.calls.reverse.assoc("StripeRetrieveInvoice").last).to eq("invoice_id" => "in_7")
    end

    it "only notes a preview, or a subscription that is not ours" do
      deliver("invoice.upcoming", { "object" => "invoice" })
      expect(world.names).to eq(["MarkStripeEventApplied"])
      state.replace("account_id" => nil)
      deliver("customer.subscription.updated", { "id" => "sub_1", "object" => "subscription" })
      expect(world.names).not_to include("StripeRetrieveInvoice")
    end
  end

  it "opens Stripe's page only for a customer Stripe knows" do
    world.answers["StripeCreatePortalSession"] = { "url" => "https://stripe.test/portal" }
    input = { "account_id" => account_id, "return_url" => "http://app.test/billing" }
    expect(run(described_class::OpenPortal, input)).to be_nil
    world.answers["CoreGetBillingRefs"] = { "stripe_customer_id" => "cus_1" }
    expect(run(described_class::OpenPortal, input)).to eq("https://stripe.test/portal")
  end

  it "sweeps on a schedule that never overlaps" do
    schedule = Jwallet::Orchestrator::Schedules.definitions.fetch("billing")
    expect(schedule.spec.intervals.map(&:every)).to eq([3_600])
    expect(schedule.action.workflow).to eq("BillingSweep")
    expect(schedule.policy.overlap).to eq(Temporalio::Client::Schedule::OverlapPolicy::SKIP)
  end
end
