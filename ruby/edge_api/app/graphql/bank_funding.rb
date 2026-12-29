# frozen_string_literal: true

# Bank accounts and the money from them, as calls to core's BankTopupsService.
module BankFunding
  V1 = Jwallet::Core::V1

  module_function

  def find(core, wallet_id:, deadline:)
    core.bank_topups.get_bank_funding(V1::GetBankFundingRequest.new(wallet_id:), deadline:)
  end
end
