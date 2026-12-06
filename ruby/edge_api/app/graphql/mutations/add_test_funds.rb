# frozen_string_literal: true

module Mutations
  # Credits the buyer's wallet with sandbox money from the platform's test
  # funding account. Core refuses unless JWALLET_ALLOW_TEST_FUNDING=1.
  class AddTestFunds < WalletMutation
    description "Add sandbox money to the signed-in buyer's wallet (test servers only)"

    def resolve(amount_minor:, currency:, idempotency_key:)
      guarded do
        prepare!(idempotency_key)
        amount = Wallets.money!(amount_minor, currency, limit: Wallets::TEST_FUNDS_LIMIT)
        wallet_id = own_wallet_id(currency)
        request = Jwallet::Core::V1::FundForTestRequest.new(idempotency: @idempotency, wallet_id:, amount:)
        core.wallet.fund_for_test(request, deadline: core_deadline)
        success(currency)
      end
    end
  end
end
