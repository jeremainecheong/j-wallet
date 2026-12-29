# frozen_string_literal: true

module Types
  # What a buyer can use while paying: a shop's reward and money they paid it ahead.
  module Offers
    extend ActiveSupport::Concern

    included do
      field :order_reward, OrderRewardType,
            description: "What the order's shop gives back for paying, readable before sign-in; null if nothing" do
        argument :order_id, GraphQL::Types::ID, required: true
      end

      field :payment_link_reward, OrderRewardType,
            description: "The same for a payment link, before there is an order; usable is capped by what the buyer will pay" do
        argument :code, String, required: true
      end

      field :till_sale_reward, OrderRewardType,
            description: "The same for a sale at the counter; usable covers what was sold, never the tip" do
        argument :code, String, required: true
      end

      field :order_prepaid, MoneyType,
            description: "What the buyer paid the order's shop ahead, with gift cards and deals, and can spend on it, or null" do
        argument :order_id, GraphQL::Types::ID, required: true
      end

      field :payment_link_prepaid, MoneyType, description: "The same for a payment link, before there is an order" do
        argument :code, String, required: true
      end

      field :till_sale_prepaid, MoneyType, description: "The same for a sale at the counter" do
        argument :code, String, required: true
      end
    end

    def order_reward(order_id:) = reward_in(offered(order_id:))
    def payment_link_reward(code:) = reward_in(offered(payment_link_code: code))
    def till_sale_reward(code:) = reward_in(offered(till_sale_code: code))

    def order_prepaid(order_id:) = offered(order_id:)&.prepaid
    def payment_link_prepaid(code:) = offered(payment_link_code: code)&.prepaid
    def till_sale_prepaid(code:) = offered(till_sale_code: code)&.prepaid

    private

    def reward_in(found)
      return unless found&.reward

      { shop: found.reward, usable: Checkout.money(found.usable_minor, found.reward.credit.currency) }
    end

    # The page reads several of these together, so core is asked once.
    def offered(**subject)
      return if subject.values.any?(&:blank?)

      found = context[:offers] ||= {}
      found.fetch(subject) do
        found[subject] = Checkout.offer(core, **subject, buyer_id: context[:buyer_id], deadline: core_deadline)
      end
    end
  end
end
