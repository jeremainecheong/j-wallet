# frozen_string_literal: true

module Types
  # One kind of email a buyer can turn off.
  class EmailPreferenceType < BaseObject
    graphql_name "EmailPreference"

    field :category, ID, null: false
    field :title, String, null: false
    field :description, String, null: false
    field :enabled, Boolean, null: false
  end
end
