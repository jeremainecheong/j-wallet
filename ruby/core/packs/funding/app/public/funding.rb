# frozen_string_literal: true

# How buyers fund payments beyond a plain wallet payment: card top-ups and
# funding plans. Both settle through card payments' settlement hooks.
module Funding
  module_function

  # Hooks the top-up and funding plan handlers into card payments. Called
  # once at boot (lib/jwallet/core.rb).
  def register_settlements!
    Payments::CardPayments.register_settlement("topup", Topups.settlement)
    Payments::CardPayments.register_settlement("funding_plan", FundingPlans.settlement)
  end
end
