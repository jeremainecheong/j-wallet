# frozen_string_literal: true

module Types
  # A payment planned for a date, once or again and again.
  class ScheduleType < BaseObject
    graphql_name "Schedule"

    field :id, ID, null: false
    field :amount, MoneyType, null: false
    field :note, String, description: "The person it goes to reads it"
    field :every, ScheduleEveryEnum, null: false
    field :first_on, GraphQL::Types::ISO8601Date, null: false
    field :next_on, GraphQL::Types::ISO8601Date, description: "Null once it is over"
    field :until_on, GraphQL::Types::ISO8601Date
    field :paused, Boolean, null: false
    field :misses, Integer, null: false, description: "Dates missed in a row"
    field :missed_why, String, description: "Why the last try did not work, in words for the buyer"
    field :to_email, String, description: "Set when it goes to a person who has signed up"
    field :to_buyer_id, ID, description: "Set when it goes to a person"
    field :pot_id, ID, description: "Set when it goes into one of the buyer's pots"
    field :pot_name, String

    def note = object.note.presence
    def every = object.every.to_s.delete_prefix("SCHEDULE_EVERY_")
    def first_on = Date.iso8601(object.first_on)
    def next_on = object.next_on.presence&.then { Date.iso8601(it) }
    def until_on = object.until_on.presence&.then { Date.iso8601(it) }
    def missed_why = object.missed_why.presence
    def to_email = object.to_email.presence
    def to_buyer_id = object.to_owner_id.presence
    def pot_id = object.pot_id.presence
    def pot_name = object.pot_name.presence
  end
end
