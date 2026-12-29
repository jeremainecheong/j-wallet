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
    field :schedules, [ScheduleType], null: false, description: "Planned payments that are not over, soonest first"
    field :spending, SpendingType, null: false, description: "What the buyer paid shops, by month and shop, and their budgets" do
      argument :time_zone, String, required: true, description: 'Such as "Asia/Singapore"; a month starts at midnight there'
      argument :months, Integer, required: false, default_value: 6, description: "1 to 12, this month included"
    end
    field :activity, WalletActivityPageType, null: false,
                                             description: "What moved, and card purchases, newest first. Narrowed, " \
                                                          "a page may be short, even empty, and still have a nextCursor" do
      argument :first, Integer, required: false, default_value: 20, description: "1 to 100"
      argument :after, String, required: false, description: "nextCursor from the previous page"
      argument :search, String, required: false, description: "Words that must all be in it: a shop, what was bought, an amount"
      argument :kinds, [WalletActivityKindEnum], required: false
      argument :from, GraphQL::Types::ISO8601DateTime, required: false, description: "From this moment on"
      argument :before, GraphQL::Types::ISO8601DateTime, required: false,
                                                         description: "Before this moment"
    end
    field :statements, [StatementMonthType], null: false, description: "Months since the wallet opened, newest first" do
      argument :time_zone, String, required: true, description: 'Such as "Asia/Singapore"; a month starts at midnight there'
      argument :months, Integer, required: false, default_value: 12, description: "1 to 24, this month included"
    end

    def bank = BankFunding.find(context.fetch(:core), wallet_id: object.fetch(:id), deadline: CoreClient.deadline)

    def savings = Savings.all(context.fetch(:core), wallet_id: object.fetch(:id), deadline: CoreClient.deadline)

    def pot(id:)
      Savings.pot(context.fetch(:core), wallet_id: object.fetch(:id), pot_id: id, deadline: CoreClient.deadline)
    end

    def schedules = Schedules.all(context.fetch(:core), wallet_id: object.fetch(:id), deadline: CoreClient.deadline)

    def spending(time_zone:, months:)
      Spending.find(context.fetch(:core), wallet_id: object.fetch(:id), time_zone:, months:, deadline: CoreClient.deadline)
    rescue GRPC::InvalidArgument => e
      raise GraphQL::ExecutionError.new(e.details, extensions: { code: "INVALID" })
    end

    def activity(first:, after: nil, **filter)
      Wallets.activity(context.fetch(:core), wallet_id: object.fetch(:id), first:, after:, deadline: CoreClient.deadline,
                                             **filter)
    end

    def statements(time_zone:, months:)
      Wallets.statements(context.fetch(:core), wallet_id: object.fetch(:id), time_zone:, months:, deadline: CoreClient.deadline)
    end
  end
end
