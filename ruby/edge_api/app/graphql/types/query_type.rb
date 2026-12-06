# frozen_string_literal: true

module Types
  # Buyer queries.
  class QueryType < BaseObject
    graphql_name "Query"

    field :viewer, BuyerType, description: "The signed-in buyer, or null"

    field :checkout, CheckoutType, description: "An order and the ways the buyer can pay it; null if no such order" do
      argument :order_id, ID, required: true
    end

    field :payment_attempt, PaymentAttemptType, description: "A card payment attempt; null if no such attempt" do
      argument :id, ID, required: true
    end

    def viewer
      context[:buyer_id] && { id: context[:buyer_id] }
    end

    # Order ids are random UUIDs handed to the buyer by the merchant, so
    # knowing the id is what lets a buyer see the order (like a checkout link).
    def checkout(order_id:)
      buyer_id = buyer_id!
      order = Checkout.find_order(core, order_id, deadline: core_deadline)
      return unless order

      { order:, funding_options: Checkout.funding_options(core, buyer_id:, order:, deadline: core_deadline) }
    end

    # Attempt ids are random UUIDs returned only to the buyer who started the
    # attempt, like order ids.
    def payment_attempt(id:)
      buyer_id!
      Checkout.find_attempt(core, id, deadline: core_deadline)
    end
  end
end
