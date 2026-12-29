# frozen_string_literal: true

require_relative "grpc_support"
require_relative "order_proto"
require_relative "tax_proto"

module Jwallet
  module Core
    # gRPC transport for gift cards and prepaid deals.
    class PrepaidService < Jwallet::Core::V1::PrepaidService::Service
      include GrpcSupport
      include OrderProto
      include TaxProto

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def list_credits(request, _call)
        handle do
          rows = if request.merchant_id.empty?
                   ::Prepaid.of_buyer(@db, request.buyer_id)
                 else
                   ::Prepaid.usable(@db, merchant_id: request.merchant_id, owner_id: request.buyer_id, currency: request.currency)
                 end
          names = @db[Merchants::TABLE].where(id: rows.map { it[:merchant_id] }).select_hash(:id, :name)
          V1::ListCreditsResponse.new(credits: rows.map { credit(it, names[it[:merchant_id]]) })
        end
      end

      def put_prepaid(request, _call)
        handle do
          order = Jwallet::Shared::Db.transaction(@db) do
            ::Prepaid.put_own!(@db, order_id: request.order_id, credit_ids: request.credit_ids.to_a, buyer_id: request.buyer_id)
          end
          V1::PutPrepaidResponse.new(order: itemize(order_proto(Orders.to_h(order))))
        end
      end

      def pay_with_prepaid(request, _call)
        handle do
          result = Payments.pay_with_prepaid(@db, **idempotency(request), order_id: request.order_id,
                                                                          expected: request.expected_minor.nonzero?,
                                                                          buyer_id: given(request.buyer_id),
                                                                          receipt_email: given(request.receipt_email))
          order = Orders.to_h(Orders.find!(@db, result.fetch("order_id")))
          payment_id = result.fetch("payment_id")
          V1::PayWithPrepaidResponse.new(payment_id:, order: order_proto(order, money: { order["id"] => { payment_id: } }))
        end
      end

      private

      def given(text) = text.empty? ? nil : text

      def credit(row, merchant_name)
        V1::PrepaidCredit.new(**row.slice(:id, :merchant_id, :kind, :status), merchant_name: merchant_name.to_s,
                                                                              paid: V1::Money.new(amount_minor: row[:paid], currency: row[:currency]),
                                                                              value_minor: row[:value], balance_minor: row[:balance],
                                                                              created_at: moment(row[:created_at]))
      end
    end
  end
end
