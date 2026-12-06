# frozen_string_literal: true

require "rails_helper"

RSpec.describe PaymentWorkflows do
  let(:client) { instance_double(Temporalio::Client) }
  let(:attempt) do
    PB::CardPaymentAttempt.new(attempt_id: "a-1", order_id: "o-1", amount: PB::Money.new(amount_minor: 2_500, currency: "USD"),
                               capture_method: "automatic", stripe_payment_method_id: "pm_card_visa")
  end

  before { described_class.client = client }
  after { described_class.client = nil }

  it "starts PaymentWorkflow with an id derived from the attempt" do
    allow(client).to receive(:start_workflow)

    expect(described_class.start(attempt)).to be(true)
    expect(client).to have_received(:start_workflow).with(
      "PaymentWorkflow",
      { "attempt_id" => "a-1", "order_id" => "o-1", "amount_minor" => 2_500, "currency" => "USD",
        "capture_method" => "automatic", "stripe_payment_method_id" => "pm_card_visa", "stripe_customer_id" => nil },
      id: "card-payment-a-1", task_queue: "jwallet-core"
    )
  end

  it "treats an already started workflow as done" do
    allow(client).to receive(:start_workflow)
      .and_raise(Temporalio::Error::WorkflowAlreadyStartedError.new(workflow_id: "card-payment-a-1",
                                                                    workflow_type: "PaymentWorkflow", run_id: "r"))

    expect(described_class.start(attempt)).to be(false)
  end
end
