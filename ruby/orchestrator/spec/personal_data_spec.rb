# frozen_string_literal: true

require "securerandom"
require "temporalio/client"
require "temporalio/testing"
require "temporalio/worker"
require_relative "../lib/jwallet/orchestrator/personal_data"

RSpec.describe Jwallet::Orchestrator::PersonalData do
  let(:v1) { Jwallet::Core::V1 }
  let(:stub) { instance_double(v1::PersonalDataService::Stub) }
  let(:customer) { v1::SweepPersonalDataResponse::Customer.new(deletion_id: "d1", stripe_customer_id: "cus_1") }

  before { described_class.stub = stub }
  after { described_class.stub = nil }

  def activity(klass, *) = Temporalio::Testing::ActivityEnvironment.new.run(klass.new, *)

  it "passes on whom to delete at Stripe" do
    allow(stub).to receive(:sweep_personal_data).and_return(v1::SweepPersonalDataResponse.new(customers: [customer], failed: 1))
    expect(activity(described_class::Sweep))
      .to eq("customers" => [{ "deletion_id" => "d1", "stripe_customer_id" => "cus_1" }], "failed" => 1)
  end

  it "records what was deleted there" do
    allow(stub).to receive(:record_deleted_at_stripe).and_return(v1::RecordDeletedAtStripeResponse.new)
    activity(described_class::RecordDeletedAtStripe, "d1")
    expect(stub).to have_received(:record_deleted_at_stripe).with(v1::RecordDeletedAtStripeRequest.new(deletion_id: "d1"),
                                                                  anything)
  end
end
