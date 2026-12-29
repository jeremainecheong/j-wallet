# frozen_string_literal: true

require "temporalio/client"
require "jwallet/orchestrator/subscriptions"

RSpec.describe Jwallet::Orchestrator::Subscriptions do
  let(:v1) { Jwallet::Core::V1 }

  describe described_class::Run do
    subject(:run) { described_class.new(client:, clock: -> { now.shift || 1_000 }) }

    let(:client) { instance_double(Temporalio::Client, start_workflow: nil) }
    let(:now) { [0, 1, 2] }
    let(:stub) { instance_double(v1::SubscriptionsService::Stub) }

    before { Jwallet::Orchestrator::Subscriptions.stub = stub }
    after { Jwallet::Orchestrator::Subscriptions.stub = nil }

    def answer(due, *attempts, set_aside: 0) = v1::RunSubscriptionsResponse.new(due:, attempts:, set_aside:)

    it "keeps going while there is more, and starts a payment workflow for each card" do
      attempt = v1::CardPaymentAttempt.new(attempt_id: "a-1", kind: "ORDER", order_id: "o-1", capture_method: "automatic",
                                           amount: v1::Money.new(amount_minor: 2_500, currency: "USD"), recurring: "RENEWAL",
                                           stripe_payment_method_id: "pm_1", stripe_customer_id: "cus_1",
                                           created_at: "2026-12-29T00:00:00Z")
      allow(stub).to receive(:run_subscriptions).and_return(answer(50, attempt), answer(3, set_aside: 1))

      expect(run.execute("lane" => 1, "lanes" => 4)).to eq("due" => 53, "started" => 1, "set_aside" => 1)
      expect(stub).to have_received(:run_subscriptions)
        .with(have_attributes(limit: 50, lane: 1, lanes: 4), deadline: anything).twice
      expect(client).to have_received(:start_workflow).with(
        "PaymentWorkflow", hash_including("attempt_id" => "a-1", "recurring" => "RENEWAL", "stripe_customer_id" => "cus_1"),
        hash_including(id: "card-payment-a-1")
      )
    end

    it "leaves the rest for the next minute when time is up" do
      now.replace([0, 60])
      allow(stub).to receive(:run_subscriptions).and_return(answer(50))
      expect(run.execute("lane" => 0, "lanes" => 1)).to include("due" => 50)
    end
  end
end
