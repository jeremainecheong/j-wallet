# frozen_string_literal: true

require_relative "grpc_support"
require_relative "order_proto"

module Jwallet
  module Core
    # gRPC transport for discount codes.
    class DiscountsService < Jwallet::Core::V1::DiscountsService::Service
      include GrpcSupport
      include OrderProto

      # Message field => column. 0 on the wire means not set.
      OPTIONAL = { percent_bps: :percent_bps, amount_minor: :amount, max_uses: :max_uses }.freeze

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def create_discount(request, _call)
        handle do
          asked = request.discount or raise ArgumentError, "discount is required"
          terms = { code: asked.code, kind: asked.kind, currency: asked.currency, min_spend: asked.min_spend_minor,
                    once_per_customer: asked.once_per_customer, expires_at: asked.expires_at && Time.at(asked.expires_at.seconds),
                    **OPTIONAL.to_h { |field, column| [column, asked[field.to_s].nonzero?] } }
          discount(Discounts.create(@db, **idempotency(request), merchant_id: request.merchant_id, terms:))
        end
      end

      def list_discounts(request, _call)
        handle do
          rows = Discounts.list(@db, merchant_id: request.merchant_id)
          results = Discounts.results(@db, rows.map { it[:id] })
          V1::ListDiscountsResponse.new(discounts: rows.map { discount(it, results[it[:id]]) })
        end
      end

      def stop_discount(request, _call)
        handle { discount(Discounts.stop(@db, merchant_id: request.merchant_id, id: request.id)) }
      end

      def apply_discount(request, _call)
        handle do
          buyer_id = request.buyer_id.empty? ? nil : request.buyer_id
          order = Discounts.apply(@db, order_id: request.order_id, code: request.code, buyer_id:)
          V1::ApplyDiscountResponse.new(order: named(order))
        end
      end

      def remove_discount(request, _call)
        handle { V1::RemoveDiscountResponse.new(order: named(Discounts.remove(@db, order_id: request.order_id))) }
      end

      private

      # The order as checkout shows it, with the shop's name.
      def named(row)
        order_proto(Orders.to_h(row)).tap { it.merchant_name = Merchants.find!(@db, row[:merchant_id])[:name].to_s }
      end

      def discount(row, result = Discounts.results(@db, [row[:id]])[row[:id]])
        money = ->(amount_minor) { V1::Money.new(amount_minor:, currency: row[:currency]) }
        numbers = OPTIONAL.transform_values { |column| row[column].to_i }
        V1::Discount.new(
          **row.slice(:id, :code, :kind, :currency, :once_per_customer), **numbers,
          min_spend_minor: row[:min_spend], active: working?(row), expires_at: moment(row[:expires_at]),
          created_at: moment(row[:created_at]), uses: result[:uses],
          sales: money.call(result[:sales]), given: money.call(result[:given])
        )
      end

      def working?(row) = row[:status] == "ACTIVE" && (row[:expires_at].nil? || row[:expires_at] > Time.now)
      def moment(time) = time && Google::Protobuf::Timestamp.new(seconds: time.to_i, nanos: time.nsec)
    end
  end
end
