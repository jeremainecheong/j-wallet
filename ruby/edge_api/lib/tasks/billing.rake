# frozen_string_literal: true

namespace :jwallet do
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
