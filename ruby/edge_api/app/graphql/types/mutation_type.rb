# frozen_string_literal: true

module Types
  # Buyer mutations.
  class MutationType < BaseObject
    graphql_name "Mutation"

    field :approve_order, mutation: Mutations::ApproveOrder
    field :pay_as_guest, mutation: Mutations::PayAsGuest
    field :open_payment_link_order, mutation: Mutations::OpenPaymentLinkOrder
    field :open_till_order, mutation: Mutations::OpenTillOrder
    field :demo_sign_in, mutation: Mutations::DemoSignIn
    field :start_sign_in, mutation: Mutations::StartSignIn
    field :verify_sign_in, mutation: Mutations::VerifySignIn
    field :sign_out, mutation: Mutations::SignOut
    field :sign_out_everywhere, mutation: Mutations::SignOutEverywhere
    field :set_email_preference, mutation: Mutations::SetEmailPreference
    field :save_payment_method, mutation: Mutations::SavePaymentMethod
    field :set_default_payment_method, mutation: Mutations::SetDefaultPaymentMethod
    field :remove_payment_method, mutation: Mutations::RemovePaymentMethod
    field :add_test_funds, mutation: Mutations::AddTestFunds
    field :send_money, mutation: Mutations::SendMoney
    field :request_money, mutation: Mutations::RequestMoney
    field :pay_money_request, mutation: Mutations::PayMoneyRequest
    field :decline_money_request, mutation: Mutations::DeclineMoneyRequest
    field :remind_money_request, mutation: Mutations::RemindMoneyRequest
    field :close_money_requests, mutation: Mutations::CloseMoneyRequests
    field :unblock_requester, mutation: Mutations::UnblockRequester
    field :top_up_wallet, mutation: Mutations::TopUpWallet
    field :link_bank_account, mutation: Mutations::LinkBankAccount
    field :remove_bank_account, mutation: Mutations::RemoveBankAccount
    field :top_up_from_bank, mutation: Mutations::TopUpFromBank
    field :set_auto_top_up, mutation: Mutations::SetAutoTopUp
    field :turn_off_auto_top_up, mutation: Mutations::TurnOffAutoTopUp
    field :submit_buyer_profile, mutation: Mutations::SubmitBuyerProfile
    field :start_identity_verification, mutation: Mutations::StartIdentityVerification
    field :verify_identity_for_test, mutation: Mutations::VerifyIdentityForTest
  end
end
