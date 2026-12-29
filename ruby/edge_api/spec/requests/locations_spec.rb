# frozen_string_literal: true

RSpec.describe "Dashboard locations", type: :request do
  let(:locations) { instance_double(PB::LocationsService::Stub) }
  let(:base) { "/app/organisations/#{organisation_id}/locations" }
  let(:harbour) { PB::Location.new(id: "l-1", name: "Harbour", address: "1 Quay") }

  before do
    CoreClient.stub!(locations:)
    allow(locations).to receive_messages(list_locations: PB::ListLocationsResponse.new(locations: [harbour]),
                                         save_location: harbour, close_location: harbour)
    sign_in_as(:owner)
    member_of_organisation(:owner, permissions: %w[account.manage])
  end

  it "lists the shop's places" do
    get base, headers: session_headers
    expect(json).to eq("object" => "list", "has_more" => false,
                       "data" => [{ "id" => "l-1", "object" => "location", "name" => "Harbour", "address" => "1 Quay",
                                    "closed" => false }])
    expect(locations).to have_received(:list_locations).with(PB::ListLocationsRequest.new(merchant_id:), any_args)
    get base, params: { closed: 1, merchant_id: live_merchant_id }, headers: session_headers
    expect(locations).to have_received(:list_locations)
      .with(PB::ListLocationsRequest.new(merchant_id: live_merchant_id, closed: true), any_args)
  end

  it "opens, changes and closes one, and notes who did" do
    post base, params: { name: "Harbour", address: "1 Quay" }, headers: session_headers
    expect(json).to include("name" => "Harbour")
    patch "#{base}/l-1", params: { name: "Harbour" }, headers: session_headers
    delete "#{base}/l-1", headers: session_headers
    [["", "1 Quay"], ["l-1", ""]].each do |id, address|
      expect(locations).to have_received(:save_location)
        .with(PB::SaveLocationRequest.new(merchant_id:, id:, name: "Harbour", address:), any_args)
    end
    expect(locations).to have_received(:close_location).with(PB::CloseLocationRequest.new(merchant_id:, id: "l-1"), any_args)
    %w[location.opened location.changed location.closed].each do |action|
      expect(accounts_stub).to have_received(:record_audit_event)
        .with(have_attributes(action:, target: "Harbour"), any_args)
    end
  end

  it "lets the team look, and only owners and admins change" do
    member_of_organisation(:viewer)
    get base, headers: session_headers
    expect(response).to have_http_status(:ok)
    post base, params: { name: "Mine" }, headers: session_headers
    expect(response).to have_http_status(:forbidden)
    expect(locations).not_to have_received(:save_location)
  end

  it "refuses a merchant of somebody else" do
    get base, params: { merchant_id: "99999999-9999-4999-8999-999999999999" }, headers: session_headers
    expect(response).to have_http_status(:not_found)
  end
end
