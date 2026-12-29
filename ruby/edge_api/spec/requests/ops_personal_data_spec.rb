# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Personal data for staff", type: :request do
  let(:stub) { instance_double(PB::PersonalDataService::Stub) }

  around do |example|
    saved = ENV.fetch("OPS_API_TOKEN", nil)
    ENV["OPS_API_TOKEN"] = "ops-spec-token"
    example.run
  ensure
    ENV["OPS_API_TOKEN"] = saved
    ENV.delete("JWALLET_SHARED_DEMO")
  end

  before { CoreClient.stub!(personal_data: stub) }

  def headers = { "Authorization" => "Bearer ops-spec-token", "X-Client-Ip" => "203.0.113.9", "X-Ops-Session" => "s1" }
  def look_up = post("/ops/personal-data/lookups", params: { account: " b1 ", reason: "Court order" }, headers:, as: :json)

  it "shows what the clean-up did" do
    rule = PB::DataCleanup::Rule.new(key: "emails", what: "Emails", keep: "90 days", removed: 3, removed_total: 9)
    allow(stub).to receive(:get_data_cleanup).and_return(PB::DataCleanup.new(rules: [rule], scheduled: 2, held: 1, deleted: 4))
    get("/ops/personal-data", headers:)
    expect(json).to include("scheduled" => 2, "held" => 1, "deleted" => 4, "may_look_up" => false,
                            "rules" => [include("key" => "emails", "keep" => "90 days", "ran_at" => nil, "removed_total" => 9)])
  end

  it "looks up who a deleted account belonged to, and keeps the answer out of caches" do
    allow(stub).to receive(:look_up_deleted_account).and_return(PB::DeletedAccount.new(email: "ines@example.com"))
    look_up
    expect(json).to include("email" => "ines@example.com")
    expect(response.headers["Cache-Control"]).to include("no-store")
    expect(stub).to have_received(:look_up_deleted_account).with(
      PB::LookUpDeletedAccountRequest.new(staff: PB::StaffContext.new(session_token: "s1", ip: "203.0.113.9"), buyer_id: "b1",
                                          reason: "Court order"), anything
    )
  end

  it "says who may look, and refuses it in the shared demo" do
    allow(stub).to receive(:look_up_deleted_account).and_raise(GRPC::PermissionDenied)
    look_up
    expect([response.status, json.dig("error", "code")]).to eq([403, "ROLE"])
    ENV["JWALLET_SHARED_DEMO"] = "1"
    look_up
    expect(json.dig("error", "code")).to eq("SHARED_DEMO")
  end
end
