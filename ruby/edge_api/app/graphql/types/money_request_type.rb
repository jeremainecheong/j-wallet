# frozen_string_literal: true

module Types
  # A request for money as the person asked sees it.
  class MoneyRequestType < BaseObject
    graphql_name "MoneyRequest"

    field :amount, MoneyType, null: false
    field :created_at, GraphQL::Types::ISO8601DateTime, null: false
    field :expires_at, GraphQL::Types::ISO8601DateTime, null: false
    field :for_viewer, Boolean, null: false, description: "The signed-in buyer is the person asked"
    field :id, ID, null: false
    field :known, Boolean, null: false, description: "The signed-in buyer has sent this person money before"
    field :merchant_name, String, description: "The shop, when a shop payment is being split"
    field :note, String, null: false
    field :payer_hint, String, null: false, description: "The address it was sent to, mostly hidden"
    field :requester_email, String, null: false
    field :requester_id, ID, null: false
    field :status, MoneyRequestStatusEnum, null: false
    field :total, MoneyType, null: false, description: "The whole bill this is a share of"

    def merchant_name = object.merchant_name.presence
    def created_at = Time.at(object.created_at.seconds).utc
    def expires_at = Time.at(object.expires_at.seconds).utc
  end
end
