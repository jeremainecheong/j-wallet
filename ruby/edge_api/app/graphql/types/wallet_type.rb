# frozen_string_literal: true

module Types
  # The buyer's stored-value wallet in one currency.
  class WalletType < BaseObject
    graphql_name "Wallet"

    field :id, ID, null: false
    field :currency, String, null: false
    field :available, MoneyType, null: false, description: "What the buyer can spend now"
    field :bank, BankFundingType, null: false, description: "Linked bank accounts and money from them"
    field :savings, SavingsType, null: false, description: "Money set aside in pots, and round-ups"
    field :pot, SavingsPotType, description: "One pot, open or closed; null when it is not this wallet's" do
      argument :id, ID, required: true
    end
    field :activity, WalletActivityPageType, null: false,
                                             description: "Balance movements from the ledger plus card purchases, newest first" do
      argument :first, Integer, required: false, default_value: 20, description: "1 to 100"
      argument :after, String, required: false, description: "nextCursor from the previous page"
    end

    def bank = BankFunding.find(context.fetch(:core), wallet_id: object.fetch(:id), deadline: CoreClient.deadline)

    def savings = Savings.all(context.fetch(:core), wallet_id: object.fetch(:id), deadline: CoreClient.deadline)

    def pot(id:)
      Savings.pot(context.fetch(:core), wallet_id: object.fetch(:id), pot_id: id, deadline: CoreClient.deadline)
    end

    def activity(first:, after: nil)
      Wallets.activity(context.fetch(:core), wallet_id: object.fetch(:id), first:, after:, deadline: CoreClient.deadline)
    end
  end
end
