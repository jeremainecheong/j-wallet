# frozen_string_literal: true

module Types
  # The signed-in buyer.
  class BuyerType < BaseObject
    graphql_name "Buyer"

    field :id, ID, null: false
    field :email, String, description: "Null for sandbox demo buyers, who have no account"
    field :wallet, WalletType, null: false, description: "The buyer's wallet in a currency, opened on first use" do
      argument :currency, String, required: false, default_value: "USD", description: "ISO 4217 code"
    end

    field :payment_methods, [SavedPaymentMethodType], null: false,
                                                      description: "Saved cards, default first; empty for sandbox guests"
    field :identity, BuyerIdentityType, null: false, description: "KYC tier, wallet limits and what to do next"

    field :rewards, [ShopRewardType], null: false, description: "Where the buyer stands at shops with rewards, latest visit first"

    field :prepaid, [BuyerShopType], null: false,
                                     description: "Money to spend at one shop only, and shops bought from lately that sell it"

    field :subscriptions, [SubscriptionType], null: false,
                                              description: "What the buyer pays for regularly; ended ones for a while"

    field :shops, [ShopConsentType], null: false, description: "Shops the buyer shares their name and email with"

    field :email_preferences, [EmailPreferenceType], null: false,
                                                     description: "Emails the buyer can turn off; empty for sandbox guests"

    field :push, PushSettingsType, description: "Notifications on the device asking; null where there are none to turn on" do
      argument :endpoint, String, required: false, description: "The browser's address for them, if it has one"
    end
    field :personal_data, PersonalDataType, description: "Whether the account is going to be deleted; null for sandbox guests"

    field :money_requests, [MoneyRequestType], null: false,
                                               description: "Requests waiting for the buyer to pay, newest first"
    field :money_asks, MoneyAskPageType, null: false, description: "What the buyer asked others for, newest first" do
      argument :first, Integer, required: false, default_value: 20, description: "1 to 50"
      argument :after, String, required: false, description: "nextCursor from the previous page"
    end
    field :blocked_requesters, [BlockedRequesterType], null: false, description: "People whose requests the buyer never sees"

    field :passkeys, [PasskeyType], null: false, description: "Oldest first; empty for sandbox guests"
    field :session_locks, Boolean, null: false,
                                   description: "Whether this session asks for a passkey when it was not used for a while"

    def passkeys = Passkeys.list(context.fetch(:core), buyer_id: object.fetch(:id), deadline: CoreClient.deadline)
    def session_locks = context[:buyer_session]&.locks || false

    def push(endpoint: nil)
      PushDevice.settings(context.fetch(:core), owner: "buyer:#{object.fetch(:id)}", endpoint:, deadline: CoreClient.deadline)
    end

    def personal_data
      PersonalData.find(context.fetch(:core), buyer_id: object.fetch(:id), deadline: CoreClient.deadline)
    end

    def money_requests
      MoneyRequests.incoming(context.fetch(:core), buyer_id: object.fetch(:id), deadline: CoreClient.deadline)
    end

    def money_asks(first:, after: nil)
      MoneyRequests.asks(context.fetch(:core), buyer_id: object.fetch(:id), first:, after:, deadline: CoreClient.deadline)
    end

    def blocked_requesters
      MoneyRequests.blocked(context.fetch(:core), buyer_id: object.fetch(:id), deadline: CoreClient.deadline)
    end

    def email_preferences
      EmailPreferences.list(context.fetch(:core), buyer_id: object.fetch(:id), deadline: CoreClient.deadline)
    end

    def email
      return object[:email] if object.key?(:email)

      context.fetch(:core).buyers.get_buyer_account(
        Jwallet::Core::V1::GetBuyerAccountRequest.new(buyer_id: object.fetch(:id)), deadline: CoreClient.deadline
      ).account.email
    rescue GRPC::NotFound
      nil
    end

    def subscriptions
      Subscriptions.list(context.fetch(:core), buyer_id: object.fetch(:id), deadline: CoreClient.deadline)
    end

    def rewards
      context.fetch(:core).rewards.list_buyer_rewards(
        Jwallet::Core::V1::ListBuyerRewardsRequest.new(buyer_id: object.fetch(:id)), deadline: CoreClient.deadline
      ).rewards
    end

    def prepaid
      context.fetch(:core).deals.list_buyer_shops(
        Jwallet::Core::V1::ListBuyerShopsRequest.new(buyer_id: object.fetch(:id)), deadline: CoreClient.deadline
      ).shops
    end

    def shops
      context.fetch(:core).customers.list_shop_consents(
        Jwallet::Core::V1::ListShopConsentsRequest.new(buyer_id: object.fetch(:id)), deadline: CoreClient.deadline
      ).shops
    end

    def payment_methods
      SavedCards.list(context.fetch(:core), buyer_id: object.fetch(:id), deadline: CoreClient.deadline)
    end

    def identity
      Kyc.find(context.fetch(:core), buyer_id: object.fetch(:id), deadline: CoreClient.deadline)
    end

    def wallet(currency:)
      Wallets.find(context.fetch(:core), buyer_id: object.fetch(:id), currency:, deadline: CoreClient.deadline)
    end
  end
end
