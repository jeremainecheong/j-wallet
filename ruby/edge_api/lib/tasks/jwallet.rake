# frozen_string_literal: true

namespace :jwallet do
  desc "Create and onboard a merchant, print a secret API key: bin/rails jwallet:merchant NAME='Shop' FEE_BPS=290 " \
       "ONBOARD=stripe|test|none"
  task merchant: :environment do
    v1 = Jwallet::Core::V1
    idempotency = v1::IdempotencyContext.new(actor: "ops:rake", key: SecureRandom.uuid)
    name = ENV.fetch("NAME", "Demo Shop")
    merchant_id = CoreClient.merchants.create_merchant(
      v1::CreateMerchantRequest.new(idempotency:, name:, fee_bps: Integer(ENV.fetch("FEE_BPS", "290")))
    ).merchant_id
    key = CoreClient.merchants.create_api_key(v1::CreateApiKeyRequest.new(merchant_id:))
    puts "merchant_id: #{merchant_id}"
    puts "secret key:  #{key.secret}  (shown once)"

    # Merchants take payments only after Stripe onboarding.
    case ENV.fetch("ONBOARD", "stripe")
    when "stripe"
      # The Stripe fake verifies when its link is opened; the sandbox needs a person.
      fake = ENV.fetch("STRIPE_API_BASE", "").present?
      result = MerchantOnboarding.run(merchant_id, legal_name: name, email: "support@#{merchant_id[0, 8]}.example",
                                                   follow_link: fake)
      puts "onboarding:  #{result['eligible'] ? 'verified, can take payments' : "open #{result['url']} to finish"}"
      abort "onboarding did not finish against the Stripe fake" if fake && !result["eligible"]
    when "test"
      CoreClient.onboarding.verify_for_test(v1::VerifyForTestRequest.new(idempotency:, merchant_id:))
      puts "onboarding:  verified with a synthetic account (payouts to it fail)"
    end
  end

  desc "Agree a merchant's own rates, or drop them without CARD_BPS: bin/rails jwallet:rates MERCHANT=<id> " \
       "CARD_BPS=250 CARD_FIXED=20 WALLET_BPS=50 WALLET_FIXED=0 ACTOR=ops:you REASON='volume deal'"
  task rates: :environment do
    v1 = Jwallet::Core::V1
    rates = if ENV["CARD_BPS"]
              v1::Rates.new(card_fee_bps: Integer(ENV.fetch("CARD_BPS")), card_fee_fixed: Integer(ENV.fetch("CARD_FIXED")),
                            wallet_fee_bps: Integer(ENV.fetch("WALLET_BPS")),
                            wallet_fee_fixed: Integer(ENV.fetch("WALLET_FIXED")))
            end
    request = v1::SetMerchantRatesRequest.new(actor: ENV.fetch("ACTOR"), merchant_id: ENV.fetch("MERCHANT"),
                                              reason: ENV.fetch("REASON"), rates:)
    applied = CoreClient.billing.set_merchant_rates(request, deadline: CoreClient.deadline)
    puts "card:   #{applied.card_fee_bps} bps + #{applied.card_fee_fixed}"
    puts "wallet: #{applied.wallet_fee_bps} bps + #{applied.wallet_fee_fixed}"
  end
end
