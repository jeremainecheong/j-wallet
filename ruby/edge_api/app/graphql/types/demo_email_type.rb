# frozen_string_literal: true

module Types
  # An email in the sandbox's pretend inbox.
  class DemoEmailType < BaseObject
    graphql_name "DemoEmail"

    field :id, ID, null: false
    field :to, String, null: false, method: :recipient
    field :from, String, null: false, method: :sender
    field :subject, String, null: false
    field :preview, String, null: false
    field :sent_at, GraphQL::Types::ISO8601DateTime, null: false
    field :html, String, null: false, description: "Empty in lists; ask demoEmail for the body"
    field :text, String, null: false, description: "Empty in lists; ask demoEmail for the body"

    def sent_at = Time.at(object.sent_at_unix).utc
  end
end
