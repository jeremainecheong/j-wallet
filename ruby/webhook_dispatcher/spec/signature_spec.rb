# frozen_string_literal: true

RSpec.describe Jwallet::WebhookDispatcher::Signature do
  let(:body) { '{"id":"evt"}' }
  let(:secret) { "whsec_test" }
  let(:now) { 1_733_475_600 }

  it "verifies a header it produced" do
    header = described_class.header(body, secret, timestamp: now)
    expect(header).to match(/\At=#{now},v1=\h{64}\z/o)
    expect(described_class.verify!(body, header, secret, now:)).to be(true)
  end

  it "rejects a changed body, a wrong secret and a stale timestamp" do
    header = described_class.header(body, secret, timestamp: now)
    error = described_class::VerificationError
    expect { described_class.verify!("#{body} ", header, secret, now:) }.to raise_error(error, /no signature/)
    expect { described_class.verify!(body, header, "whsec_other", now:) }.to raise_error(error, /no signature/)
    expect { described_class.verify!(body, header, secret, now: now + 301) }.to raise_error(error, /tolerance/)
  end

  it "accepts any one of several v1 signatures, for secret rotation" do
    old = described_class.compute(body, "whsec_old", now)
    header = "t=#{now},v1=#{old},v1=#{described_class.compute(body, secret, now)}"
    expect(described_class.verify!(body, header, "whsec_old", now:)).to be(true)
    expect(described_class.verify!(body, header, secret, now:)).to be(true)
  end

  it "rejects malformed headers" do
    %w[garbage t=abc,v1=00 v1=00].each do |header|
      expect do
        described_class.verify!(body, header, secret, now:)
      end.to raise_error(described_class::VerificationError, /malformed/)
    end
  end
end
