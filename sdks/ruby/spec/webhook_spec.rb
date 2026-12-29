# frozen_string_literal: true

RSpec.describe JWallet::Webhook do
  vectors = JSON.parse(File.read(File.join(__dir__, "../../testdata/webhook_signatures.json")))

  let(:secret) { vectors["secret"] }

  vectors.fetch("cases").each do |vector|
    it "#{vector['valid'] ? 'accepts' : 'refuses'} #{vector['name']}" do
      check = ->(with) { described_class.construct_event(vector["body"].b, vector["header"], with, now: vector["now"]) }
      if vector["valid"]
        expect(check.call(secret).type).to eq("order.completed")
        expect(check.call(["old", secret]).data.order.merchant_reference).to eq("caf\u00e9 \u2615 no. 7")
      else
        expect { check.call(secret) }.to raise_error(JWallet::SignatureVerificationError)
      end
    end
  end

  it "signs test bodies, and never accepts an empty secret" do
    body = '{"type":"order.created"}'
    header = described_class.generate_test_header(body, "s")
    expect(described_class.construct_event(body, header, "s").type).to eq("order.created")
    expect { described_class.construct_event(body, header, "") }
      .to raise_error(JWallet::SignatureVerificationError)
  end
end
