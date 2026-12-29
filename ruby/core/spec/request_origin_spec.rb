# frozen_string_literal: true

require "jwallet/core/request_origin"

RSpec.describe Jwallet::Core::RequestOrigin do
  def origin(metadata)
    described_class.new.request_response(call: Struct.new(:metadata).new(metadata)) { Risk.origin }
  end

  it "tells fraud checks where the person is, for this request only" do
    expect(origin("x-risk-address" => "a1", "x-risk-device" => "d1")).to eq(Risk::Origin.new(address: "a1", device: "d1"))
    expect(origin("x-risk-address" => "", "x-risk-device" => "d" * 500)).to eq(Risk::Origin.new(address: nil, device: "d" * 64))
    expect(origin({})).to eq(Risk::NOWHERE)
    expect(Risk.origin).to eq(Risk::NOWHERE)
  end
end
