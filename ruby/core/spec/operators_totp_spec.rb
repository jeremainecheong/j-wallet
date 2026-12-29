# frozen_string_literal: true

require "jwallet/core"

RSpec.describe "Operators::Totp" do
  it "matches the RFC 6238 test vectors" do
    { 59 => "287082", 1_111_111_109 => "081804", 1_234_567_890 => "005924", 20_000_000_000 => "353130" }.each do |time, code|
      expect(Operators::Totp.code("12345678901234567890", time / 30)).to eq(code)
    end
  end
end
