# frozen_string_literal: true

require_relative "grpc_support"
require_relative "product_proto"

module Jwallet
  module Core
    # The part of TillService that keeps the shop's product list (catalog pack).
    module ProductCalls
      V1 = Jwallet::Core::V1

      def save_till_item(request, _call)
        handle do
          item(Catalog.save(@db, merchant_id: request.merchant_id, id: request.id.empty? ? nil : request.id, name: request.name,
                                 price: request.price_minor, count: request.stock && count(request.stock),
                                 **ProductProto.given(request)))
        end
      end

      def archive_till_item(request, _call)
        handle { item(Catalog.archive(@db, merchant_id: request.merchant_id, id: request.id)) }
      end

      def set_till_item_stock(request, _call)
        handle do
          raise ArgumentError, "stock is required" unless request.stock

          item(Catalog.count(@db, merchant_id: request.merchant_id, id: request.id, **count(request.stock)))
        end
      end

      def add_product_photo(request, _call)
        handle do
          V1::AddProductPhotoResponse.new(photo_id: Catalog::Photos.add(@db, merchant_id: request.merchant_id,
                                                                             bytes: request.image))
        end
      end

      def get_product_photo(request, _call)
        handle do
          photo = Catalog::Photos.find!(@db, request.id)
          V1::GetProductPhotoResponse.new(type: photo[:type], image: String.new(photo[:bytes]))
        end
      end

      private

      def item(row) = ProductProto.build(row)
      def count(stock) = { count: stock.has_count? ? stock.count : nil, seen: stock.has_seen? ? stock.seen : nil }
    end
  end
end
