# frozen_string_literal: true

require "rails_helper"
require_relative "support"

RSpec.describe EmailPreferences do
  include BuyerGraphqlHelpers

  let(:v1) { Jwallet::Core::V1 }
  let(:receipts) { v1::EmailPreference.new(category: "receipts", title: "Receipts", description: "When you pay", enabled: false) }
  let(:demo_email) do
    v1::DemoEmail.new(id: "e-1", recipient: "ana@example.com", sender: "jwallet", subject: "Hi", preview: "There",
                      html: "<p>Hi</p>")
  end

  it "lists the buyer's choices" do
    allow(buyers_stub).to receive(:get_buyer_account).and_return(v1::GetBuyerAccountResponse.new)
    allow(emails_stub).to receive(:list_email_preferences)
      .with(having_attributes(owner: "buyer:#{BuyerGraphqlHelpers::BUYER_ID}"), anything)
      .and_return(v1::ListEmailPreferencesResponse.new(preferences: [receipts]))
    result = run_graphql("{ viewer { emailPreferences { category enabled } } }")
    expect(result.dig("data", "viewer", "emailPreferences")).to eq([{ "category" => "receipts", "enabled" => false }])
  end

  it "has nothing to choose for sandbox guests" do
    allow(buyers_stub).to receive(:get_buyer_account).and_raise(GRPC::NotFound)
    expect(run_graphql("{ viewer { emailPreferences { category } } }").dig("data", "viewer", "emailPreferences")).to eq([])
  end

  describe "setEmailPreference" do
    let(:mutation) do
      "mutation($input: SetEmailPreferenceInput!) { setEmailPreference(input: $input) " \
        "{ emailPreferences { category enabled } errors { code } } }"
    end
    let(:variables) { { "input" => { "category" => "receipts", "enabled" => false } } }

    it "changes the signed-in buyer's own choice" do
      allow(emails_stub).to receive(:set_email_preference)
        .with(having_attributes(owner: "buyer:#{BuyerGraphqlHelpers::BUYER_ID}", category: "receipts", enabled: false), anything)
        .and_return(v1::SetEmailPreferenceResponse.new(preferences: [receipts]))
      payload = run_graphql(mutation, variables:).dig("data", "setEmailPreference")
      expect(payload).to eq("emailPreferences" => [{ "category" => "receipts", "enabled" => false }], "errors" => [])
    end

    it "needs a signed-in buyer, and reports refusals" do
      expect(run_graphql(mutation, variables:, buyer_id: nil).dig("errors", 0, "extensions", "code")).to eq("UNAUTHENTICATED")
      allow(emails_stub).to receive(:set_email_preference).and_raise(GRPC::InvalidArgument)
      expect(run_graphql(mutation, variables:).dig("data", "setEmailPreference", "errors")).to eq([{ "code" => "INVALID" }])
    end
  end

  it "shows the demo inbox only when it is switched on" do
    allow(emails_stub).to receive_messages(list_demo_inbox: v1::ListDemoInboxResponse.new(emails: [demo_email]),
                                           get_demo_email: v1::GetDemoEmailResponse.new(email: demo_email))
    query = '{ demoInbox(to: "ana@example.com") { id to subject } demoEmail(id: "e-1") { html } }'
    expect(run_graphql(query, demo_inbox: true)["data"])
      .to eq("demoInbox" => [{ "id" => "e-1", "to" => "ana@example.com", "subject" => "Hi" }],
             "demoEmail" => { "html" => "<p>Hi</p>" })
    expect(run_graphql(query)["data"]).to eq("demoInbox" => nil, "demoEmail" => nil)
    expect(emails_stub).to have_received(:list_demo_inbox).once
  end
end
