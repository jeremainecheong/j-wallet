# frozen_string_literal: true

require "rails_helper"

RSpec.describe MerchantOnboarding do
  let(:client) { instance_double(Temporalio::Client) }
  let(:handle) { instance_double(Temporalio::Client::WorkflowHandle) }
  let(:onboarding) { instance_double(PB::OnboardingService::Stub) }
  let(:merchant_id) { "6a1c9f0e-2d3b-4c5d-8e9f-0a1b2c3d4e5f" }
  let(:link) { { "url" => "http://127.0.0.1:12111/_fake/onboard/acct_1", "expires_at" => 1 } }

  def onboarding_with(eligible)
    PB::GetOnboardingResponse.new(onboarding: PB::Onboarding.new(
      eligibility: [PB::ProductEligibility.new(product: "accept_payments", eligible:)]
    ))
  end

  before do
    PaymentWorkflows.client = client
    CoreClient.stub!(onboarding:)
    allow(onboarding).to receive(:submit_application)
    allow(client).to receive(:start_workflow)
    allow(client).to receive(:workflow_handle).with("merchant-onboarding-#{merchant_id}").and_return(handle)
    allow(handle).to receive(:execute_update).and_return(link)
    allow(handle).to receive(:signal)
  end

  after do
    PaymentWorkflows.client = nil
    CoreClient.reset!
  end

  def run(follow_link:)
    described_class.run(merchant_id, legal_name: "Shop", email: "ops@shop.example", follow_link:, timeout: 2)
  end

  it "submits the application, starts the workflow and returns the link for a person to open" do
    expect(run(follow_link: false)).to eq("url" => link["url"], "eligible" => false)

    expect(onboarding).to have_received(:submit_application) do |request, **|
      expect(request).to have_attributes(merchant_id:, legal_name: "Shop", country: "US", capabilities: ["card_payments"])
      expect(request.idempotency.key).to eq("submit-#{merchant_id}")
    end
    expect(client).to have_received(:start_workflow).with(
      "MerchantOnboarding", { "merchant_id" => merchant_id }, id: "merchant-onboarding-#{merchant_id}",
                                                              task_queue: "jwallet-core",
                                                              id_conflict_policy: Temporalio::WorkflowIDConflictPolicy::USE_EXISTING
    )
    expect(handle).to have_received(:execute_update).with("onboarding_link", hash_including("return_url"))
  end

  it "against the Stripe fake, opens the link, asks the workflow to re-read and waits for eligibility" do
    allow(Net::HTTP).to receive(:get_response)
    allow(onboarding).to receive(:get_onboarding).and_return(onboarding_with(false), onboarding_with(true))
    allow(described_class).to receive(:sleep)

    expect(run(follow_link: true)).to eq("url" => link["url"], "eligible" => true)
    expect(Net::HTTP).to have_received(:get_response).with(URI(link["url"]))
    expect(handle).to have_received(:signal).with("stripe_event", { "type" => "onboarding.returned" })
  end

  it "tolerates an application that was already submitted" do
    allow(onboarding).to receive(:submit_application).and_raise(GRPC::FailedPrecondition)
    expect(run(follow_link: false)["url"]).to eq(link["url"])
  end
end
