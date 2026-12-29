# frozen_string_literal: true

require "rails_helper"
require_relative "../graphql/support"

# Notifications on the device asking: buyers through GraphQL, shop teams through /app/push.
RSpec.describe "Notifications", type: :request do
  let(:push_stub) { instance_double(PB::PushService::Stub) }
  let(:endpoint) { "https://fcm.googleapis.com/fcm/send/abc" }
  let(:settings) do
    PB::PushSettings.new(public_key: "KEY", on: true, show_details: false,
                         preferences: [PB::PushPreference.new(category: "sales", title: "Sales", enabled: true,
                                                              description: "When a customer pays")])
  end

  before { CoreClient.stub!(push: push_stub) }

  describe "a shop's team" do
    before { sign_in_as(:cashier) }

    let(:owner) { "user:#{user_id}" }
    let(:user_id) { TeamSessions.resolve(session_headers["Authorization"].delete_prefix("Bearer "), fresh: true).user_id }

    it "says how this browser stands, tied to the session in use" do
      allow(push_stub).to receive(:get_push_settings)
        .with(PB::GetPushSettingsRequest.new(owner:, endpoint:, session_id: "session-1"), any_args).and_return(settings)
      post "/app/push/status", params: { endpoint: }, headers: session_headers
      expect(json).to eq("key" => "KEY", "on" => true, "show_details" => false,
                         "preferences" => [{ "category" => "sales", "title" => "Sales", "description" => "When a customer pays",
                                             "enabled" => true }])
    end

    it "turns this browser on, for the member asking whatever else they send" do
      allow(push_stub).to receive(:save_push_device)
        .with(PB::SavePushDeviceRequest.new(owner:, session_id: "session-1", endpoint:, p256dh: "P", auth: "A",
                                            show_details: true), any_args)
        .and_return(settings)
      post "/app/push", params: { endpoint:, p256dh: "P", auth: "A", show_details: true, owner: "user:else" },
                        headers: session_headers, as: :json
      expect(response).to have_http_status(:ok)
    end

    it "changes a kind, and turns off" do
      allow(push_stub).to receive(:set_push_preference)
        .with(PB::SetPushPreferenceRequest.new(owner:, category: "sales", enabled: false), any_args).and_return(settings)
      patch "/app/push", params: { category: "sales", enabled: false }, headers: session_headers, as: :json
      allow(push_stub).to receive(:remove_push_device).with(PB::RemovePushDeviceRequest.new(audience: "user", endpoint:),
                                                            any_args)
      delete "/app/push", params: { endpoint: }, headers: session_headers, as: :json
      expect(response).to have_http_status(:no_content)
      expect(push_stub).to have_received(:remove_push_device).once
    end

    it "needs a session" do
      post "/app/push/status"
      expect(response).to have_http_status(:unauthorized)
    end

    it "is not offered in the shared demo" do
      ENV["JWALLET_SHARED_DEMO"] = "1"
      post "/app/push/status", params: { endpoint: }, headers: session_headers
      expect(json).to include("key" => nil, "on" => false)
    ensure
      ENV.delete("JWALLET_SHARED_DEMO")
    end
  end

  describe "a buyer" do
    include BuyerGraphqlHelpers

    let(:owner) { "buyer:#{BuyerGraphqlHelpers::BUYER_ID}" }

    it "reads how this browser stands" do
      allow(push_stub).to receive(:get_push_settings).with(PB::GetPushSettingsRequest.new(owner:, endpoint:),
                                                           any_args).and_return(settings)
      query = "query($e: String) { viewer { push(endpoint: $e) { publicKey on showDetails preferences { category enabled } } } }"
      result = run_graphql(query, variables: { e: endpoint })
      expect(result.dig("data", "viewer", "push")).to eq("publicKey" => "KEY", "on" => true, "showDetails" => false,
                                                         "preferences" => [{ "category" => "sales", "enabled" => true }])
    end

    it "turns it on, and hears when the browser's service is not one we know" do
      query = <<~GRAPHQL
        mutation { turnOnPush(input: { endpoint: "https://x", p256dh: "P", auth: "A", showDetails: true }) { push { on } errors { code } } }
      GRAPHQL
      request = PB::SavePushDeviceRequest.new(owner:, endpoint: "https://x", p256dh: "P", auth: "A", show_details: true)
      allow(push_stub).to receive(:save_push_device).with(request, any_args).and_return(settings)
      expect(run_graphql(query).dig("data", "turnOnPush")).to eq("push" => { "on" => true }, "errors" => [])
      allow(push_stub).to receive(:save_push_device).and_raise(GRPC::InvalidArgument)
      expect(run_graphql(query).dig("data", "turnOnPush")).to eq("push" => nil, "errors" => [{ "code" => "INVALID" }])
    end

    it "needs to be signed in to change anything" do
      query = 'mutation { turnOffPush(input: { endpoint: "https://x" }) { turnedOff } }'
      expect(run_graphql(query, buyer_id: nil).dig("errors", 0, "extensions", "code")).to eq("UNAUTHENTICATED")
    end

    it "stops notifications on sign-out, even when the session had run out or core is away" do
      query = 'mutation { signOut(input: { pushEndpoint: "https://x" }) { signedOut } }'
      allow(push_stub).to receive(:remove_push_device).with(
        PB::RemovePushDeviceRequest.new(audience: "buyer", endpoint: "https://x"), any_args
      )
      expect(run_graphql(query, buyer_id: nil).dig("data", "signOut", "signedOut")).to be(true)
      expect(push_stub).to have_received(:remove_push_device).once
      allow(push_stub).to receive(:remove_push_device).and_raise(GRPC::Unavailable)
      expect(run_graphql(query, buyer_id: nil).dig("data", "signOut", "signedOut")).to be(true)
    end
  end
end
