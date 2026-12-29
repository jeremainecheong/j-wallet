# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe Jwallet::StripeBridge::Activities::LinkBankAccount do
  let(:setup_intents) { instance_double(Stripe::SetupIntentService) }
  let(:client) { instance_double(Stripe::StripeClient, v1: instance_double(Stripe::V1Services, setup_intents:)) }
  let(:input) do
    { "payment_method_id" => "pm_usBankAccount_success", "customer_id" => "cus_1", "idempotency_key" => "link-1",
      "ip_address" => "203.0.113.1", "user_agent" => "Safari" }
  end

  def setup_intent(status)
    bank = { bank_name: "STRIPE TEST BANK", last4: "6789", account_type: "checking", fingerprint: "fp_1" }
    Stripe::SetupIntent.construct_from(
      { id: "seti_1", object: "setup_intent", status:, last_setup_error: nil,
        payment_method: { id: "pm_bank", object: "payment_method", type: "us_bank_account", us_bank_account: bank } }
    )
  end

  it "confirms the account with the buyer's agreement and returns what core records" do
    allow(setup_intents).to receive(:create).and_return(setup_intent("succeeded"))

    expect(described_class.new(client:).execute(input)).to eq(
      "payment_method_id" => "pm_bank", "bank_name" => "STRIPE TEST BANK", "last4" => "6789",
      "account_type" => "checking", "fingerprint" => "fp_1"
    )
    online = { ip_address: "203.0.113.1", user_agent: "Safari" }
    expect(setup_intents).to have_received(:create).with(
      hash_including(customer: "cus_1", payment_method: "pm_usBankAccount_success", confirm: true, usage: "off_session",
                     mandate_data: { customer_acceptance: { type: "online", online: } }),
      { idempotency_key: "link-1" }
    )
  end

  it "does not take an account the bank has yet to confirm" do
    allow(setup_intents).to receive(:create).and_return(setup_intent("requires_action"))

    expect { described_class.new(client:).execute(input) }
      .to raise_error(Temporalio::Error::ApplicationError) { |e| expect([e.type, e.non_retryable]).to eq(["StripeCardError", true]) }
  end
end
