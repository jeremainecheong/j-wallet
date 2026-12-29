# frozen_string_literal: true

require_relative "grpc_support"
require_relative "order_proto"
require_relative "tax_proto"

module Jwallet
  module Core
    # gRPC transport for gift cards.
    class GiftCardsService < Jwallet::Core::V1::GiftCardsService::Service
      include GrpcSupport
      include OrderProto
      include TaxProto

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def get_gift_shop(request, _call) = handle { shop(::GiftCards.shop(@db, request.merchant_id)) }

      def set_gift_shop(request, _call)
        handle { shop(::GiftCards.set_shop(@db, merchant_id: request.merchant_id, enabled: request.enabled)) }
      end

      def get_gift_results(request, _call)
        handle do
          currency = ::GiftCards.shop(@db, request.merchant_id)[:currency]
          found = ::GiftCards.results(@db, request.merchant_id)
          totals = %i[taken unspent].to_h { [it, V1::Money.new(amount_minor: found[it], currency:)] }
          V1::GetGiftResultsResponse.new(cards: found[:cards].map { sold(it) }, sold: found[:sold], **totals)
        end
      end

      def get_gift_seller(request, _call)
        handle do
          by = request.merchant_id.empty? ? { code: request.code } : { merchant_id: request.merchant_id }
          found = ::GiftCards.selling!(@db, **by)
          V1::GiftSeller.new(**found.slice(:merchant_id, :code, :currency), merchant_name: found[:name],
                                                                            least_minor: ::GiftCards::AMOUNTS.min, most_minor: ::GiftCards::AMOUNTS.max)
        end
      end

      def buy_gift_card(request, _call)
        handle do
          words = { from_name: request.from_name, to_name: request.to_name, message: request.message, to_email: request.to_email }
          order_id = ::GiftCards.buy(@db, **idempotency(request), shop_code: request.shop_code, amount: request.amount_minor,
                                                                  buyer_id: given(request.buyer_id), **words)
          V1::BuyGiftCardResponse.new(order: order(Orders.find!(@db, order_id)))
        end
      end

      def get_gift_card(request, _call) = handle { card(::GiftCards.find!(@db, request.code)) }
      def get_sold_gift_card(request, _call) = handle { card(::GiftCards.sold!(@db, request.order_id)) }

      def claim_gift_card(request, _call)
        handle { card(::GiftCards.claim(@db, code: request.code, buyer_id: request.buyer_id)) }
      end

      def use_gift_card(request, _call)
        handle do
          row = ::GiftCards.use(@db, order_id: request.order_id, code: request.code, buyer_id: given(request.buyer_id))
          V1::UseGiftCardResponse.new(order: order(row))
        end
      end

      def remove_gift_cards(request, _call)
        handle { V1::RemoveGiftCardsResponse.new(order: order(::GiftCards.remove(@db, order_id: request.order_id))) }
      end

      private

      def given(text) = text.empty? ? nil : text
      def order(row) = itemize(order_proto(Orders.to_h(row)))
      def shop(row) = V1::GiftShop.new(**row.slice(:enabled, :code, :currency))

      def card(row)
        V1::GiftCard.new(
          **row.slice(:code, :merchant_id, :merchant_name, :status, :from_name, :to_name, :message, :order_id),
          **row.slice(:to_email, :owner_id, :buyer_id).transform_values(&:to_s), **money_on(row)
        )
      end

      def sold(row)
        V1::SoldGiftCard.new(**row.slice(:order_id, :last4, :status), **money_on(row), claimed: !row[:claimed_at].nil?,
                                                                                       created_at: moment(row[:created_at]))
      end

      def money_on(row)
        { value: V1::Money.new(amount_minor: row[:value], currency: row[:currency]), left_minor: row[:balance] + row[:held] }
      end
    end
  end
end
