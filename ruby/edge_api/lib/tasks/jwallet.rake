# frozen_string_literal: true

namespace :jwallet do
  desc "Create a merchant and print a secret API key: bin/rails jwallet:merchant NAME='Shop' FEE_BPS=290"
  task merchant: :environment do
    v1 = Jwallet::Core::V1
    idempotency = v1::IdempotencyContext.new(actor: "ops:rake", key: SecureRandom.uuid)
    merchant_id = CoreClient.merchants.create_merchant(
      v1::CreateMerchantRequest.new(idempotency:, name: ENV.fetch("NAME", "Demo Shop"),
                                    fee_bps: Integer(ENV.fetch("FEE_BPS", "290")))
    ).merchant_id
    key = CoreClient.merchants.create_api_key(v1::CreateApiKeyRequest.new(merchant_id:))
    puts "merchant_id: #{merchant_id}"
    puts "secret key:  #{key.secret}  (shown once)"
  end
end
