# frozen_string_literal: true

module Types
  # Money a buyer set aside, for a goal or without one.
  class SavingsPotType < BaseObject
    graphql_name "SavingsPot"

    field :id, ID, null: false
    field :name, String, null: false
    field :balance, MoneyType, null: false
    field :goal, MoneyType
    field :target_on, GraphQL::Types::ISO8601Date, description: "When the buyer wants to have the goal"
    field :goal_reached, Boolean, null: false, description: "Stays true when money is taken out again"
    field :closed, Boolean, null: false
    field :created_at, GraphQL::Types::ISO8601DateTime, null: false
    field :moves, SavingsMovePageType, null: false, description: "What went in and out, newest first" do
      argument :first, Integer, required: false, default_value: 20, description: "1 to 100"
      argument :after, String, required: false, description: "nextCursor from the previous page"
    end

    def target_on = object.target_on.presence&.then { Date.iso8601(it) }
    def created_at = Time.at(object.created_at.seconds, object.created_at.nanos, :nsec).utc

    def moves(first:, after: nil)
      wallet_id = Checkout.wallet_id(context.fetch(:core), buyer_id: context.fetch(:buyer_id),
                                                           currency: object.balance.currency, deadline: CoreClient.deadline)
      page = Savings.page(context.fetch(:core), wallet_id:, pot_id: object.id, first:, after:, deadline: CoreClient.deadline)
      { entries: page.moves, next_cursor: page.next_cursor.presence }
    end
  end
end
