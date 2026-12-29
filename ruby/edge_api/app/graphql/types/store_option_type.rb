# frozen_string_literal: true

module Types
  # What a customer chooses about an item: size, milk, extras.
  class StoreOptionType < BaseObject
    graphql_name "StoreOption"

    field :id, ID, null: false
    field :name, String, null: false
    field :one, Boolean, null: false, description: "Exactly one choice; otherwise none, some or all"
    field :choices, [StoreChoiceType], null: false

    def one = object.kind == :KIND_ONE
  end
end
