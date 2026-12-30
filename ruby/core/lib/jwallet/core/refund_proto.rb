# frozen_string_literal: true

require_relative "grpc_support"

module Jwallet
  module Core
    # Refunds as protobuf messages, for the services that answer with one.
    module RefundProto
      V1 = Jwallet::Core::V1

      private

      # db: where the shop's payments are, when that is not here.
      def refund_proto(refund, db = @db)
        payment = Payments.find!(db, refund["payment_id"])
        V1::Refund.new(
          merchant_id: payment[:merchant_id], stripe_payment_intent_id: payment[:stripe_payment_intent_id].to_s,
          payment_type: payment[:method],
          id: refund["id"], payment_id: refund["payment_id"], order_id: refund["order_id"],
          amount: V1::Money.new(amount_minor: refund["amount_minor"], currency: refund["currency"]),
          status: :"REFUND_STATUS_#{refund['status']}", reason: refund["reason"].to_s,
          failure_reason: refund["failure_reason"].to_s, journal_id: refund["journal_id"],
          resolution_journal_id: refund["resolution_journal_id"].to_s, stripe_refund_id: refund["stripe_refund_id"].to_s
        )
      end
    end
  end
end
