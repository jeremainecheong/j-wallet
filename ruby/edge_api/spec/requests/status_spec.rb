# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Status page", type: :request do
  let(:status) { instance_double(PB::StatusService::Stub) }
  let(:incident) do
    PB::Incident.new(id: "i1", kind: "INCIDENT", title: "Emails are late", level: "DEGRADED", stage: "MONITORING",
                     components: ["emails"], starts_at_unix: 1_800_000_000,
                     updates: [PB::IncidentUpdate.new(id: "u1", stage: "MONITORING", body: "Better",
                                                      created_at_unix: 1_800_000_000)])
  end
  let(:page) do
    day = PB::StatusDay.new(day: "2026-12-29", operational_seconds: 3600, degraded_seconds: 60)
    PB::GetStatusResponse.new(components: [PB::StatusComponent.new(name: "emails", level: "DEGRADED", days: [day])],
                              open: [incident], checked_at_unix: 1_800_000_000)
  end

  before do
    Rails.cache.clear
    CoreClient.stub!(status:)
  end

  describe "GET /status" do
    it "tells anyone how things are, and asks core only once in a while" do
      allow(status).to receive(:get_status).and_return(page)
      2.times { get "/status" }
      expect(json).to include("stale" => false, "checked_at" => "2027-01-15T08:00:00Z", "past" => [])
      expect(json["components"]).to eq([{ "name" => "emails", "level" => "DEGRADED", "since" => nil,
                                          "days" => [["2026-12-29", 3600, 60, 0]] }])
      expect(json.dig("open", 0)).to include("title" => "Emails are late", "automatic" => false, "ends_at" => nil)
      expect(status).to have_received(:get_status).once
    end

    it "repeats the last answer, marked stale, when core is away" do
      allow(status).to receive(:get_status).and_return(page)
      get "/status"
      allow(status).to receive(:get_status).and_raise(GRPC::Unavailable.new("down"))
      travel(1.hour) { get "/status" }
      expect(response).to have_http_status(:ok)
      expect(json).to include("stale" => true, "components" => [include("name" => "emails")])
    end

    it "says so when it knows nothing" do
      allow(status).to receive(:get_status).and_raise(GRPC::Unavailable.new("down"))
      get "/status"
      expect([response.status, json]).to eq([503, { "stale" => true }])
    end
  end

  describe "staff" do
    around do |example|
      saved = ENV.fetch("OPS_API_TOKEN", nil)
      ENV["OPS_API_TOKEN"] = "ops-spec-token"
      example.run
    ensure
      ENV["OPS_API_TOKEN"] = saved
      ENV.delete("JWALLET_SHARED_DEMO")
    end

    let(:web) { { "Authorization" => "Bearer ops-spec-token", "X-Client-Ip" => "203.0.113.9", "X-Ops-Session" => "ops_live" } }
    let(:body) do
      { key: "k1", kind: "MAINTENANCE", title: "Move", level: "OPERATIONAL", components: ["payouts"], body: "Soon", starts_at: 5,
        ends_at: 9 }
    end

    def open_one(headers: web) = post("/ops/incidents", params: body, headers:, as: :json)

    def add_update
      post("/ops/incidents/i1/updates", params: { key: "k2", stage: "RESOLVED", body: "Fixed" }, headers: web, as: :json)
    end

    it "opens an incident and adds to it, and the public page follows at once" do
      allow(status).to receive_messages(get_status: page, open_incident: incident, update_incident: incident)
      get "/status"
      open_one
      expect(json).to include("id" => "i1", "updates" => [include("body" => "Better")])
      get "/status"
      expect(status).to have_received(:get_status).twice
      staff = PB::StaffContext.new(session_token: "ops_live", ip: "203.0.113.9")
      expect(status).to have_received(:open_incident)
        .with(have_attributes(staff:, id: "k1", kind: "MAINTENANCE", components: ["payouts"], starts_at_unix: 5,
                              ends_at_unix: 9), any_args)
      add_update
      expect(status).to have_received(:update_incident)
        .with(have_attributes(staff:, id: "k2", incident_id: "i1", stage: "RESOLVED", body: "Fixed"), any_args)
    end

    it "refuses everyone but the web server, and everyone in the shared demo" do
      open_one(headers: web.merge("Authorization" => "Bearer no"))
      expect(response).to have_http_status(:unauthorized)
      ENV["JWALLET_SHARED_DEMO"] = "1"
      open_one
      expect([response.status, json.dig("error", "code")]).to eq([403, "SHARED_DEMO"])
    end

    it "says what went wrong in words" do
      { GRPC::Unauthenticated => [401, "OPERATOR_SESSION"], GRPC::PermissionDenied => [403, "ROLE"],
        GRPC::NotFound => [404, "NOT_FOUND"], GRPC::FailedPrecondition => [409, "CLOSED"],
        GRPC::InvalidArgument => [422, "INVALID"],
        GRPC::Unavailable => [503, "RETRY"] }.each do |error, answer|
        allow(status).to receive(:update_incident).and_raise(error.new("x"))
        add_update
        expect([response.status, json.dig("error", "code")]).to eq(answer)
      end
    end
  end
end
