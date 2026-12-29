# frozen_string_literal: true

module Types
  # What the buyer asked for: one bill and everyone's answer.
  class MoneyAskType < BaseObject
    graphql_name "MoneyAsk"

    field :created_at, GraphQL::Types::ISO8601DateTime, null: false
    field :id, ID, null: false
    field :merchant_name, String, description: "The shop, when a shop payment is being split"
    field :note, String, null: false
    field :order_id, ID, description: "The shop payment being split"
    field :own_share, MoneyType, null: false, description: "What the buyer covers; zero for a plain request"
    field :shares, [MoneyAskShareType], null: false
    field :total, MoneyType, null: false

    def merchant_name = object.merchant_name.presence
    def order_id = object.order_id.presence
    def created_at = Time.at(object.created_at.seconds).utc
  end
end
