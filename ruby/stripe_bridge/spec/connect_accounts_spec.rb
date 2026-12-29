# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe Jwallet::StripeBridge::Activities do
  let(:accounts) { instance_double(Stripe::AccountService) }
  let(:account_links) { instance_double(Stripe::AccountLinkService) }
  let(:client) { instance_double(Stripe::StripeClient, v1: instance_double(Stripe::V1Services, accounts:, account_links:)) }
  let(:merchant_id) { "6a1c9f0e-2d3b-4c5d-8e9f-0a1b2c3d4e5f" }

  def account(**fields)
    Stripe::Account.construct_from({ id: "acct_1", object: "account" }.merge(fields))
  end

  describe Jwallet::StripeBridge::Activities::CreateConnectedAccount do
    let(:input) do
      { "merchant_id" => merchant_id, "idempotency_key" => "merchant-#{merchant_id}-connected-account",
        "business_name" => "Maple Books", "business_type" => "company", "country" => "US", "email" => "ops@maple.example",
        "requested_capabilities" => %w[card_payments transfers], "workflow_id" => "merchant-onboarding-#{merchant_id}" }
    end

    it "creates an Express-dashboard account with manual payouts, using core's durable key" do
      allow(accounts).to receive(:create).and_return(account)

      expect(described_class.new(client:).execute(input)).to eq("account_id" => "acct_1")
      expect(accounts).to have_received(:create).with(
        hash_including(
          country: "US", business_type: "company", business_profile: { name: "Maple Books" },
          controller: hash_including(stripe_dashboard: { type: "express" }, losses: { payments: "application" }),
          capabilities: { card_payments: { requested: true }, transfers: { requested: true } },
          settings: { payouts: { schedule: { interval: "manual" } } },
          metadata: { jwallet_merchant_id: merchant_id, jwallet_workflow_id: "merchant-onboarding-#{merchant_id}" }
        ),
        { idempotency_key: "merchant-#{merchant_id}-connected-account" }
      )
    end

    it "fails without retry when Stripe rejects the request" do
      allow(accounts).to receive(:create).and_raise(Stripe::InvalidRequestError.new("Invalid country", "country"))
      expect { described_class.new(client:).execute(input) }
        .to raise_error(Temporalio::Error::ApplicationError) { |e| expect([e.type, e.non_retryable]).to eq(["StripeInvalidRequest", true]) }
    end
  end

  describe Jwallet::StripeBridge::Activities::CreateAccountLink do
    it "asks for an onboarding link that collects everything eventually due" do
      link = Stripe::AccountLink.construct_from(object: "account_link", url: "https://connect.stripe.com/setup/e/x",
                                                expires_at: 1_900_000_000)
      allow(account_links).to receive(:create).and_return(link)

      result = described_class.new(client:).execute("account_id" => "acct_1", "return_url" => "https://r", "refresh_url" => "https://f")
      expect(result).to eq("url" => "https://connect.stripe.com/setup/e/x", "expires_at" => 1_900_000_000)
      expect(account_links).to have_received(:create)
        .with(hash_including(account: "acct_1", type: "account_onboarding", collection_options: { fields: "eventually_due" }), {})
    end
  end

  describe Jwallet::StripeBridge::Activities::RetrieveAccount do
    let(:banks) do
      [{ id: "ba_eur", object: "bank_account", currency: "eur", default_for_currency: true },
       { id: "ba_1", object: "bank_account", currency: "usd", default_for_currency: true, bank_name: "First Bank",
         last4: "6789", fingerprint: "fp_1", available_payout_methods: %w[standard instant], account_holder_name: "Rae" }]
    end

    it "names no payout account before Stripe has one, and a debit card by its brand" do
      expect(described_class.snapshot(account)["payout_account"]).to be_nil
      card = { id: "card_1", object: "card", currency: "usd", brand: "Visa", last4: "4242",
               available_payout_methods: ["standard"] }
      found = described_class.snapshot(account(external_accounts: { object: "list", data: [card] }))["payout_account"]
      expect(found).to include("id" => "card_1", "kind" => "card", "name" => "Visa", "instant" => false)
    end

    it "keeps capability statuses and requirement names, and drops everything else" do
      allow(accounts).to receive(:retrieve).and_return(
        account(charges_enabled: true, payouts_enabled: false, details_submitted: true, email: "ops@maple.example",
                individual: { first_name: "Rae", dob: { day: 1 } },
                capabilities: { transfers: "pending" },
                default_currency: "usd",
                external_accounts: { object: "list", data: banks },
                requirements: { currently_due: [], past_due: [], pending_verification: ["individual.id_number"],
                                eventually_due: ["individual.id_number"], disabled_reason: nil, current_deadline: nil })
      )

      result = described_class.new(client:).execute("account_id" => "acct_1")
      expect(result["snapshot"]).to eq(
        "id" => "acct_1", "charges_enabled" => true, "payouts_enabled" => false, "details_submitted" => true,
        "capabilities" => { "transfers" => "pending" },
        "requirements" => { "currently_due" => [], "eventually_due" => ["individual.id_number"], "past_due" => [],
                            "pending_verification" => ["individual.id_number"],
                            "disabled_reason" => nil, "current_deadline" => nil },
        "payout_account" => { "id" => "ba_1", "kind" => "bank_account", "name" => "First Bank", "last4" => "6789",
                              "fingerprint" => "fp_1", "instant" => true }
      )
      expect(Time.iso8601(result["observed_at"])).to be_within(5).of(Time.now)
      expect(accounts).to have_received(:retrieve).with("acct_1", {}, {})
    end
  end
end
