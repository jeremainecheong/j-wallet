# frozen_string_literal: true

module Types
  # Gift cards: the page that sells them, one by its code, and one somebody bought.
  module Gifts
    extend ActiveSupport::Concern

    included do
      field :gift_shop, GiftShopType, description: "The shop behind a page that sells gift cards; null while it sells none" do
        argument :code, String, required: true
      end

      field :gift_card, GiftCardType, description: "A gift card by its code, readable before sign-in; null if there is none" do
        argument :code, String, required: true
      end

      field :bought_gift_card, BoughtGiftCardType,
            description: "The gift card an order bought, for its buyer or with buyGiftCard's token; null for anyone else" do
        argument :order_id, GraphQL::Types::ID, required: true
        argument :token, String, required: false
      end
    end

    def gift_shop(code:)
      core.gift_cards.get_gift_seller(Jwallet::Core::V1::GetGiftSellerRequest.new(code:), deadline: core_deadline)
    rescue GRPC::NotFound, GRPC::InvalidArgument
      nil
    end

    def gift_card(code:)
      core.gift_cards.get_gift_card(Jwallet::Core::V1::GetGiftCardRequest.new(code:), deadline: core_deadline)
    rescue GRPC::NotFound, GRPC::InvalidArgument
      nil
    end

    def bought_gift_card(order_id:, token: nil)
      shown = context.fetch(:gift_tokens).for?(token, order_id)
      return unless shown || context[:buyer_id]

      card = core.gift_cards.get_sold_gift_card(Jwallet::Core::V1::GetSoldGiftCardRequest.new(order_id:), deadline: core_deadline)
      card if shown || card.buyer_id == context[:buyer_id]
    rescue GRPC::NotFound, GRPC::InvalidArgument
      nil
    end
  end
end
