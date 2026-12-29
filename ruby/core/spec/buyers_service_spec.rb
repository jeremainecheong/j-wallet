# frozen_string_literal: true

require "jwallet/core/buyers_service"

RSpec.describe Jwallet::Core::BuyersService, :db do
  def v1 = Jwallet::Core::V1

  subject(:buyers) { described_class.new(db:) }

  let(:email) { "svc-#{SecureRandom.hex(6)}@example.com" }

  before { stub_const("ENV", ENV.to_h.merge("JWALLET_SHOW_SIGN_IN_CODES" => "1")) }

  it "keeps the code out of the response unless the sandbox shows codes" do
    stub_const("ENV", ENV.to_h.merge("JWALLET_SHOW_SIGN_IN_CODES" => "0"))
    expect(buyers.start_sign_in(v1::StartSignInRequest.new(email:), nil).code).to eq("")
  end

  it "signs a buyer in with a code" do
    started = buyers.start_sign_in(v1::StartSignInRequest.new(email:), nil)
    expect(started.expires_at_unix).to be > Time.now.to_i

    verified = buyers.verify_sign_in(v1::VerifySignInRequest.new(sign_in_id: started.sign_in_id, code: started.code), nil)
    expect(verified.created).to be(true)
    expect(verified.account.email).to eq(email)

    found = buyers.get_buyer_account(v1::GetBuyerAccountRequest.new(buyer_id: verified.account.buyer_id), nil)
    expect(found.account.email).to eq(email)
    expect(found.account.sessions_valid_after_unix_ms).to eq(0)
  end

  it "signs a buyer out of every device" do
    started = buyers.start_sign_in(v1::StartSignInRequest.new(email:), nil)
    verified = buyers.verify_sign_in(v1::VerifySignInRequest.new(sign_in_id: started.sign_in_id, code: started.code), nil)
    before = (Time.now.to_r * 1000).floor

    out = buyers.sign_out_everywhere(v1::GetBuyerAccountRequest.new(buyer_id: verified.account.buyer_id), nil)

    expect(out.account.sessions_valid_after_unix_ms).to be_between(before - 5_000, before + 5_000)
    expect { buyers.sign_out_everywhere(v1::GetBuyerAccountRequest.new(buyer_id: SecureRandom.uuid), nil) }
      .to raise_error(GRPC::NotFound)
  end

  it "maps a wrong code and an unknown buyer to gRPC errors with codes" do
    started = buyers.start_sign_in(v1::StartSignInRequest.new(email:), nil)
    wrong = format("%06d", (started.code.to_i + 1) % 1_000_000)
    expect { buyers.verify_sign_in(v1::VerifySignInRequest.new(sign_in_id: started.sign_in_id, code: wrong), nil) }
      .to raise_error(GRPC::Unauthenticated) { |e| expect(e.metadata["error-code"]).to eq("code_invalid") }
    expect { buyers.get_buyer_account(v1::GetBuyerAccountRequest.new(buyer_id: SecureRandom.uuid), nil) }
      .to raise_error(GRPC::NotFound)
    expect { buyers.start_sign_in(v1::StartSignInRequest.new(email: "bad"), nil) }.to raise_error(GRPC::InvalidArgument)
  end
end
