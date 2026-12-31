# frozen_string_literal: true

RSpec.describe "Feature switches", type: :request do
  let(:features) { instance_double(PB::FeaturesService::Stub) }

  before { CoreClient.stub!(features:) }

  describe "for staff" do
    around do |example|
      saved = ENV.fetch("OPS_API_TOKEN", nil)
      ENV["OPS_API_TOKEN"] = "ops-spec-token"
      example.run
    ensure
      ENV["OPS_API_TOKEN"] = saved
    end

    let(:headers) do
      { "Authorization" => "Bearer ops-spec-token", "X-Ops-Session" => "ops_session", "X-Client-Ip" => "203.0.113.9" }
    end
    let(:feature) do
      PB::Feature.new(key: "deals", name: "Prepaid deals", percentage: 100, version: 3, updated_at_unix: 1_798_500_000)
    end
    let(:page) do
      PB::FeaturePage.new(feature:, may_act: true,
                          shops: [PB::FeatureShop.new(merchant_id:, name: "Fern", mode: "TEST", enabled: true)],
                          changes: [PB::FeatureChange.new(id: "c-1", action: "SHOP_OFF", merchant_id:, shop_name: "Fern",
                                                          note: "5 requests failed within a minute", created_at_unix: 1)])
    end
    let(:merchant_id) { SecureRandom.uuid }

    before { allow(features).to receive_messages(change_feature: page, get_feature: page) }

    def press(**) = post("/ops/features/deals/changes", params: { ** }, headers:, as: :json)

    it "lists them, and for a shop what it has and why" do
      feature.on = true
      feature.because = "shop"
      allow(features).to receive(:list_features).and_return(PB::ListFeaturesResponse.new(features: [feature], may_act: true))
      get("/ops/features", params: { merchant_id: }, headers:)
      expect(json).to include("may_act" => true, "features" => [include("key" => "deals", "on" => true, "because" => "shop")])
      expect(features).to have_received(:list_features).with(have_attributes(merchant_id:), any_args)
    end

    it "shows one with its shops and history" do
      get("/ops/features/deals", headers:)
      expect(json["feature"]).not_to include("on")
      expect(json["shops"]).to eq([{ "id" => merchant_id, "name" => "Fern", "mode" => "TEST", "on" => true }])
      expect(json["changes"].first).to include("action" => "SHOP_OFF", "shop" => "Fern", "by" => nil)
    end

    it "passes a change on with who makes it" do
      press(change: "PERCENTAGE", percentage: 10, version: 3, note: "Slowly")
      expect(response).to have_http_status(:ok)
      expect(features).to have_received(:change_feature).with(
        have_attributes(key: "deals", action: "PERCENTAGE", percentage: 10, version: 3, note: "Slowly",
                        staff: have_attributes(session_token: "ops_session", ip: "203.0.113.9")), any_args
      )
    end

    it "never takes a missing percentage for nothing at all" do
      ["", "half", nil].each { press(change: "PERCENTAGE", percentage: it) }
      expect(features).to have_received(:change_feature).with(have_attributes(percentage: -1), any_args).exactly(3).times
    end

    it "says why core refused" do
      { GRPC::Aborted => [409, "CHANGED"], GRPC::PermissionDenied => [403, "ROLE"], GRPC::NotFound => [404, "NOT_FOUND"],
        GRPC::Unauthenticated => [401, "OPERATOR_SESSION"], GRPC::Unavailable => [503, "RETRY"] }.each do |error, answer|
        allow(features).to receive(:change_feature).and_raise(error.new("no"))
        press(change: "STOP")
        expect([response.status, json.dig("error", "code")]).to eq(answer)
      end
    end

    it "answers nobody but the web server" do
      get "/ops/features", headers: headers.merge("Authorization" => "Bearer guess")
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe "for a shop" do
    let(:url) { "/app/organisations/#{organisation_id}/features" }

    before do
      allow(features).to receive(:get_missing_features).and_return(PB::GetMissingFeaturesResponse.new(keys: %w[deals]))
      sign_in_as(:viewer)
      member_of_organisation(:viewer, permissions: %w[business.view])
    end

    it "tells anyone on the team what is off" do
      get url, headers: session_headers
      expect(json).to eq("missing" => %w[deals])
      expect(features).to have_received(:get_missing_features).with(PB::GetMissingFeaturesRequest.new(merchant_id:), any_args)
    end

    it "says nothing about another's shop" do
      get url, params: { merchant_id: SecureRandom.uuid }, headers: session_headers
      expect(response).to have_http_status(:not_found)
      expect(features).not_to have_received(:get_missing_features)
    end
  end
end
