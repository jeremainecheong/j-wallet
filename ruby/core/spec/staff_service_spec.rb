# frozen_string_literal: true

require "jwallet/core/staff_service"
require "jwallet/core/locations_service"
require "jwallet/core/till_service"

RSpec.describe Jwallet::Core::StaffService, :db do
  subject(:service) { described_class.new(db:) }

  let(:merchant) { new_merchant }
  let(:till) { Jwallet::Core::TillService.new(db:) }

  def v1 = Jwallet::Core::V1
  def hire(**) = service.save_staff(v1::SaveStaffRequest.new(merchant_id: merchant, name: "Wren", pin: "4821", **), nil)
  def sign_in(person_id, pin) = till.sign_in_till(v1::SignInTillRequest.new(merchant_id: merchant, person_id:, pin:), nil)

  it "adds, lists, signs in and out, and removes" do
    wren = hire
    expect(service.list_staff(v1::ListStaffRequest.new(merchant_id: merchant), nil).staff.to_a).to eq([wren])
    expect(wren).to have_attributes(name: "Wren", locked: false)
    seen = lambda do |staff_token|
      till.get_till(v1::GetTillRequest.new(merchant_id: merchant, place: v1::TillPlace.new(staff_token:)), nil)
    end
    token = sign_in(wren.id, "4821").token
    shown = v1::TillPerson.new(id: wren.id, name: "Wren")
    expect(seen[token]).to have_attributes(person: shown, staff: [shown])
    till.sign_out_till(v1::SignOutTillRequest.new(merchant_id: merchant, staff_token: token), nil)
    expect(seen[token].person).to be_nil
    service.remove_staff(v1::RemoveStaffRequest.new(merchant_id: merchant, id: wren.id), nil)
    expect(seen[""].staff).to be_empty
  end

  it "answers with codes edge_api can act on" do
    expect { sign_in(hire.id, "0000") }
      .to raise_error(GRPC::FailedPrecondition, /4 tries left/) { expect(it.metadata["error-code"]).to eq("staff_pin_wrong") }
    expect { hire(pin: "1") }.to raise_error(GRPC::InvalidArgument)
    expect { sign_in("x", "0000") }.to raise_error(GRPC::NotFound)
  end

  it "opens a place with a till in it" do
    locations = Jwallet::Core::LocationsService.new(db:)
    harbour = locations.save_location(v1::SaveLocationRequest.new(merchant_id: merchant, name: "Harbour"), nil)
    registers = -> { till.list_till_registers(v1::ListTillRegistersRequest.new(merchant_id: merchant), nil).registers.to_a }
    expect(registers[]).to contain_exactly(have_attributes(name: "Till 1", location_id: harbour.id, location_name: "Harbour"))
    request = v1::SaveTillRegisterRequest.new(merchant_id: merchant, name: "Van", location_id: harbour.id)
    van = till.save_till_register(request, nil)
    expect(registers[].map(&:name)).to eq(["Till 1", "Van"])
    till.close_till_register(v1::CloseTillRegisterRequest.new(merchant_id: merchant, id: van.id), nil)
    expect(registers[].map(&:name)).to eq(["Till 1"])
  end
end
