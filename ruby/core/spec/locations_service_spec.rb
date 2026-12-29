# frozen_string_literal: true

require "jwallet/core/locations_service"

RSpec.describe Jwallet::Core::LocationsService, :db do
  subject(:service) { described_class.new(db:) }

  let(:merchant) { new_merchant }

  def v1 = Jwallet::Core::V1
  def list(**) = service.list_locations(v1::ListLocationsRequest.new(merchant_id: merchant, **), nil).locations.to_a

  it "opens, lists and closes a place" do
    opened = service.save_location(v1::SaveLocationRequest.new(merchant_id: merchant, name: "Harbour", address: "1 Quay"), nil)
    expect(opened).to have_attributes(name: "Harbour", address: "1 Quay", closed: false)
    expect(list).to eq([opened])
    closed = service.close_location(v1::CloseLocationRequest.new(merchant_id: merchant, id: opened.id), nil)
    expect([closed.closed, list, list(closed: true)]).to eq([true, [], [closed]])
  end

  it "answers with codes edge_api can act on" do
    expect { service.close_location(v1::CloseLocationRequest.new(merchant_id: merchant, id: "x"), nil) }
      .to raise_error(GRPC::NotFound) { expect(it.metadata["error-code"]).to eq("resource_missing") }
    expect { service.save_location(v1::SaveLocationRequest.new(merchant_id: merchant), nil) }
      .to raise_error(GRPC::InvalidArgument)
  end
end
