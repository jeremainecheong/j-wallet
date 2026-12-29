# frozen_string_literal: true

require_relative "grpc_support"
require_relative "order_proto"
require_relative "tax_proto"

module Jwallet
  module Core
    # gRPC transport for prepaid deals.
    class DealsService < Jwallet::Core::V1::DealsService::Service
      include GrpcSupport
      include OrderProto
      include TaxProto

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def create_deal(request, _call)
        handle do
          price, value = [request.price, request.value].map { money(it) }
          raise ArgumentError, "price and value must be in one currency" unless price.currency == value.currency

          row = ::Deals.create(@db, **idempotency(request), merchant_id: request.merchant_id, currency: price.currency,
                                                            price: price.amount_minor, value: value.amount_minor,
                                                            **item(request.item))
          deal(row, results([row]))
        end
      end

      def list_deals(request, _call)
        handle do
          rows = ::Deals.list(@db, merchant_id: request.merchant_id)
          found = results(rows)
          V1::ListDealsResponse.new(deals: rows.map { deal(it, found) })
        end
      end

      def stop_deal(request, _call)
        handle do
          row = ::Deals.stop(@db, merchant_id: request.merchant_id, id: request.id)
          deal(row, results([row]))
        end
      end

      def list_shop_deals(request, _call)
        handle do
          merchant = Merchants.find!(@db, shop_of(request))
          rows = ::Deals.on_offer(@db, merchant_id: merchant[:id], currency: request.currency, paying_for: request.order_id)
          V1::ListShopDealsResponse.new(deals: rows.map { deal(it) }, merchant_id: merchant[:id], merchant_name: merchant[:name])
        end
      end

      def list_buyer_shops(request, _call)
        handle do
          shops = ::Deals.shops_of(@db, request.buyer_id).map do |shop|
            deals = shop[:offers].map { |offer| deal(offer) }
            held, frozen = shop.values_at(:held, :frozen).map { V1::Money.new(amount_minor: it, currency: shop[:currency]) }
            V1::BuyerShop.new(merchant_id: shop[:merchant_id], merchant_name: shop[:name], held:, frozen:, deals:)
          end
          V1::ListBuyerShopsResponse.new(shops:)
        end
      end

      def buy_deal(request, _call)
        handle do
          order_id = ::Deals.buy(@db, **idempotency(request), offer_id: request.deal_id, buyer_id: request.buyer_id)
          V1::BuyDealResponse.new(order: itemize(order_proto(Orders.to_h(Orders.find!(@db, order_id)))))
        end
      end

      private

      def shop_of(request)
        case request.shop
        when :merchant_id then request.merchant_id
        when :order_id then Orders.find!(@db, request.order_id)[:merchant_id]
        when :payment_link_code then PaymentLinks.find_by_code!(@db, request.payment_link_code)[:merchant_id]
        when :till_sale_code then ::Till::Sales.resolve(@db, code: request.till_sale_code)[:merchant_id]
        else raise ArgumentError, "say which shop"
        end
      end

      def results(rows) = ::Deals.results(@db, rows.map { it[:id] })

      def item(message)
        return {} unless message

        { item: message.name, pieces: message.pieces, paid_pieces: message.paid_pieces }
      end

      # found: from results, only for the shop itself.
      def deal(row, found = nil)
        amount = ->(amount_minor) { V1::Money.new(amount_minor:, currency: row[:currency]) }
        doing = found ? found[row[:id]] : {}
        money = doing.slice(:taken, :unspent).transform_values(&amount)
        item = V1::DealItem.new(name: row[:item], **row.slice(:pieces, :paid_pieces)) if row[:item]
        V1::Deal.new(item:, **row.slice(:id, :merchant_id), price: amount.call(row[:price]), value: amount.call(row[:value]),
                     active: row[:status] == "ACTIVE", created_at: moment(row[:created_at]),
                     sold: doing[:sold].to_i, **money)
      end
    end
  end
end
