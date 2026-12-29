# frozen_string_literal: true

RSpec.describe Jwallet::Telemetry::Redactor do
  {
    "an email address" => ["no user buyer+tag@mail.example.com here", "buyer"],
    "a secret key" => ["bad key sk_test_51Habc_DEF", "51Habc"],
    "a webhook secret" => ["secret whsec_abc+/=", "abc"],
    "a client secret" => ["pi_3Nabc_secret_XyZ123 expired", "XyZ123"],
    "a bearer token" => ["Authorization: Bearer abc.def-ghi", "abc.def"],
    "a JWT" => ["token eyJhbGciOi.eyJzdWIi.c2lnbmF0", "eyJzdWIi"],
    "a password in a URL" => ["cannot reach postgresql://core:hunter2@db:26257/jwallet", "hunter2"],
    "a card number" => ["card 4242 4242 4242 4242 declined", "4242"],
    "an unspaced card number" => ["card 4000056655665556", "400005"],
    "a phone number" => ["sms to +65 9123 4567 failed", "9123"]
  }.each do |what, (text, secret)|
    it "masks #{what}" do
      expect(described_class.text(text)).to include("[redacted]").and not_include(secret)
    end
  end

  it "keeps what an operator searches by" do
    kept = "order 6f0c9f0e-9f0b-4f63-9d5b-0a1b2c3d4e5f pi_3Nabc evt_1abc 12500 USD at 1798532055123"
    expect(described_class.text(kept)).to eq(kept)
  end

  it "masks fields by name, at any depth" do
    masked = described_class.value(order_id: "o1", buyer: { "email" => "x", full_name: "Y" }, headers: [{ authorization: "z" }])
    expect(masked).to eq(order_id: "o1", buyer: { "email" => "[redacted]", full_name: "[redacted]" },
                         headers: [{ authorization: "[redacted]" }])
  end

  it "survives invalid bytes and very long text" do
    expect(described_class.text("bad \xFF byte")).to include("bad")
    expect(described_class.text("x" * 10_000).length).to be < 4200
  end
end
