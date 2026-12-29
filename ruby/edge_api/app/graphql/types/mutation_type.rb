# frozen_string_literal: true

module Types
  # Buyer mutations.
  class MutationType < BaseObject
    graphql_name "Mutation"

    field :approve_order, mutation: Mutations::ApproveOrder
    field :pay_as_guest, mutation: Mutations::PayAsGuest
    field :pay_with_prepaid, mutation: Mutations::PayWithPrepaid
    field :claim_reward, mutation: Mutations::ClaimReward
    field :open_payment_link_order, mutation: Mutations::OpenPaymentLinkOrder
    field :open_till_order, mutation: Mutations::OpenTillOrder
    field :place_store_order, mutation: Mutations::PlaceStoreOrder
    field :cancel_store_order, mutation: Mutations::CancelStoreOrder
    field :buy_deal, mutation: Mutations::BuyDeal
    field :buy_gift_card, mutation: Mutations::BuyGiftCard
    field :claim_gift_card, mutation: Mutations::ClaimGiftCard
    field :remove_gift_cards, mutation: Mutations::RemoveGiftCards
    field :apply_code, mutation: Mutations::ApplyCode
    field :remove_code, mutation: Mutations::RemoveCode
    field :open_invoice_order, mutation: Mutations::OpenInvoiceOrder
    field :accept_quote, mutation: Mutations::AcceptQuote
    field :decline_quote, mutation: Mutations::DeclineQuote
    field :demo_sign_in, mutation: Mutations::DemoSignIn
    field :start_sign_in, mutation: Mutations::StartSignIn
    field :verify_sign_in, mutation: Mutations::VerifySignIn
    field :start_passkey_sign_in, mutation: Mutations::StartPasskeySignIn
    field :sign_in_with_passkey, mutation: Mutations::SignInWithPasskey
    field :start_passkey_setup, mutation: Mutations::StartPasskeySetup
    field :add_passkey, mutation: Mutations::AddPasskey
    field :remove_passkey, mutation: Mutations::RemovePasskey
    field :turn_on_push, mutation: Mutations::TurnOnPush
    field :turn_off_push, mutation: Mutations::TurnOffPush
    field :set_push_preference, mutation: Mutations::SetPushPreference
    field :sign_out, mutation: Mutations::SignOut
    field :sign_out_everywhere, mutation: Mutations::SignOutEverywhere
    field :set_email_preference, mutation: Mutations::SetEmailPreference
    field :set_shop_consent, mutation: Mutations::SetShopConsent
    field :answer_shop_messages, mutation: Mutations::AnswerShopMessages
    field :start_personal_data_action, mutation: Mutations::StartPersonalDataAction
    field :download_personal_data, mutation: Mutations::DownloadPersonalData
    field :schedule_account_deletion, mutation: Mutations::ScheduleAccountDeletion
    field :cancel_account_deletion, mutation: Mutations::CancelAccountDeletion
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
    field :start_subscription, mutation: Mutations::StartSubscription
    field :pay_subscription, mutation: Mutations::PaySubscription
    field :change_subscription, mutation: Mutations::ChangeSubscription
    field :switch_subscription, mutation: Mutations::SwitchSubscription
    field :use_subscription, mutation: Mutations::UseSubscription
    field :set_subscription_payment, mutation: Mutations::SetSubscriptionPayment
    field :stop_subscription_payment, mutation: Mutations::StopSubscriptionPayment
    field :top_up_wallet, mutation: Mutations::TopUpWallet
    field :link_bank_account, mutation: Mutations::LinkBankAccount
    field :remove_bank_account, mutation: Mutations::RemoveBankAccount
    field :top_up_from_bank, mutation: Mutations::TopUpFromBank
    field :set_auto_top_up, mutation: Mutations::SetAutoTopUp
    field :turn_off_auto_top_up, mutation: Mutations::TurnOffAutoTopUp
    field :create_pot, mutation: Mutations::CreatePot
    field :update_pot, mutation: Mutations::UpdatePot
    field :move_pot_money, mutation: Mutations::MovePotMoney
    field :close_pot, mutation: Mutations::ClosePot
    field :set_round_ups, mutation: Mutations::SetRoundUps
    field :turn_off_round_ups, mutation: Mutations::TurnOffRoundUps
    field :move_round_ups, mutation: Mutations::MoveRoundUps
    field :create_schedule, mutation: Mutations::CreateSchedule
    field :update_schedule, mutation: Mutations::UpdateSchedule
    field :change_schedule, mutation: Mutations::ChangeSchedule
    field :set_budget, mutation: Mutations::SetBudget
    field :submit_buyer_profile, mutation: Mutations::SubmitBuyerProfile
    field :start_identity_verification, mutation: Mutations::StartIdentityVerification
    field :verify_identity_for_test, mutation: Mutations::VerifyIdentityForTest
  end
end
