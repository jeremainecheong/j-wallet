# frozen_string_literal: true

module Types
  # A shop's online store as its customers see it. Backed by a
  # Jwallet::Core::V1::StoreFront.
  class StoreType < BaseObject
    graphql_name "Store"

    field :slug, String, null: false
    field :merchant_name, String, null: false
    field :about, String, null: false
    field :address, String, null: false, description: "Where to pick up"
    field :pickup_note, String, null: false
    field :photo_id, ID
    field :time_zone, String, null: false, description: "An IANA name; every time is on this clock"
    field :hours, [OpeningHoursType], null: false
    field :items, [StoreItemType], null: false
    field :tax_inclusive, Boolean, null: false, description: "Whether prices already have the tax in them"
    field :paused_until, GraphQL::Types::ISO8601DateTime, description: "Set while the shop takes no new orders"
    field :closes_at, GraphQL::Types::ISO8601DateTime, description: "Set while it is open"
    field :opens_at, GraphQL::Types::ISO8601DateTime, description: "Set while it is closed and will open within a week"
    field :soonest, GraphQL::Types::ISO8601DateTime,
          description: "When an order placed now could be ready; null when that is not on offer"
    field :days, [PickupDayType], null: false, description: "The days with free pickup times"

    delegate :slug, :merchant_name, :about, :pickup_note, :time_zone, to: :store

    def address = object.address
    def photo_id = store.photo_id.presence
    def hours = store.hours.ranges.to_a
    def items = object.items.map { { item: it, tax: object.tax } }
    def tax_inclusive = object.tax.inclusive
    def paused_until = time(store.paused_until)
    def closes_at = time(object.closes_at)
    def opens_at = time(object.opens_at)
    def soonest = time(object.soonest)
    def days = object.days.to_a

    private

    def store = object.store
    def time(stamp) = stamp && Time.at(stamp.seconds)
  end
end
