# frozen_string_literal: true

require "jwallet/core/merchants_service"

RSpec.describe Jwallet::Core::MerchantsService, :db do
  def v1 = Jwallet::Core::V1

  subject(:merchants) { described_class.new(db:) }

  it "creates, authenticates and revokes a key" do
    merchant_id = new_merchant
    key = merchants.create_api_key(v1::CreateApiKeyRequest.new(merchant_id:), nil)
    auth = merchants.authenticate_api_key(v1::AuthenticateApiKeyRequest.new(secret: key.secret), nil)
    expect(auth.merchant_id).to eq(merchant_id)

    merchants.revoke_api_key(v1::RevokeApiKeyRequest.new(merchant_id:, api_key_id: key.api_key_id), nil)
    expect { merchants.authenticate_api_key(v1::AuthenticateApiKeyRequest.new(secret: key.secret), nil) }
      .to raise_error(GRPC::Unauthenticated)
  end
end
