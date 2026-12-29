# frozen_string_literal: true

RSpec.describe "Dashboard tills and staff", type: :request do
  let(:till) { instance_double(PB::TillService::Stub) }
  let(:staff) { instance_double(PB::StaffService::Stub) }
  let(:base) { "/app/organisations/#{organisation_id}" }
  let(:front) { PB::TillRegister.new(id: "r1", name: "Front", location_id: "l1", location_name: "Harbour") }
  let(:wren) { PB::StaffMember.new(id: "p1", name: "Wren", location_ids: ["l1"]) }

  before do
    CoreClient.stub!(till:, staff:)
    allow(till).to receive_messages(list_till_registers: PB::ListTillRegistersResponse.new(registers: [front]),
                                    save_till_register: front, close_till_register: front)
    allow(staff).to receive_messages(list_staff: PB::ListStaffResponse.new(staff: [wren]), save_staff: wren, remove_staff: wren)
    sign_in_as(:owner)
    member_of_organisation(:owner, permissions: %w[account.manage team.manage])
  end

  def noted(action, target)
    expect(accounts_stub).to have_received(:record_audit_event).with(have_attributes(action:, target:), any_args)
  end

  it "keeps the shop's tills" do
    shown = { "id" => "r1", "object" => "till_register", "name" => "Front", "location" => "l1", "location_name" => "Harbour" }
    get "#{base}/tills", headers: session_headers
    expect(json["data"]).to eq([shown])
    post "#{base}/tills", params: { name: "Front", location: "l1" }, headers: session_headers
    expect(json).to eq(shown)
    expect(till).to have_received(:save_till_register)
      .with(PB::SaveTillRegisterRequest.new(merchant_id:, name: "Front", location_id: "l1"), any_args)
    patch "#{base}/tills/r1", params: { name: "Front", location: "l1" }, headers: session_headers
    delete "#{base}/tills/r1", headers: session_headers
    expect(till).to have_received(:close_till_register).with(PB::CloseTillRegisterRequest.new(merchant_id:, id: "r1"), any_args)
    %w[till.opened till.renamed till.closed].each { noted(it, "Front, Harbour") }
  end

  it "keeps the shop's staff, and never writes a PIN down" do
    get "#{base}/staff", headers: session_headers
    expect(json["data"]).to eq([{ "id" => "p1", "object" => "staff_member", "name" => "Wren", "locations" => ["l1"],
                                  "locked" => false }])
    post "#{base}/staff", params: { name: "Wren", pin: "4821", locations: ["l1"] }, headers: session_headers
    expect(staff).to have_received(:save_staff)
      .with(PB::SaveStaffRequest.new(merchant_id:, name: "Wren", pin: "4821", location_ids: ["l1"]), any_args)
    patch "#{base}/staff/p1", params: { name: "Wren" }, headers: session_headers
    patch "#{base}/staff/p1", params: { name: "Wren", pin: "1111" }, headers: session_headers
    delete "#{base}/staff/p1", headers: session_headers
    %w[staff.added staff.changed staff.pin_changed staff.removed].each { noted(it, "Wren") }
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    expect(filter.filter("pin" => "4821", "shipping" => "x")).to eq("pin" => "[FILTERED]", "shipping" => "x")
  end

  it "lets the team look, and only owners and admins change" do
    member_of_organisation(:viewer)
    %w[tills staff].each do |list|
      get "#{base}/#{list}", headers: session_headers
      expect(response).to have_http_status(:ok)
      post "#{base}/#{list}", params: { name: "Mine" }, headers: session_headers
      expect(response).to have_http_status(:forbidden)
    end
  end
end
