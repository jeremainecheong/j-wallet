# frozen_string_literal: true

require_relative "grpc_support"

module Jwallet
  module Core
    # Top-ups and the payment attempts that carry them, as messages. Shared by
    # the services that start them.
    module TopupMessages
      V1 = Jwallet::Core::V1

      private

      def minor(amount, currency) = V1::Money.new(amount_minor: amount, currency:)

      def attempt_proto(attempt)
        return nil unless attempt

        V1::CardAttemptToRun.new(attempt_id: attempt["attempt_id"], kind: attempt["kind"], order_id: attempt["order_id"].to_s,
                                 amount: minor(attempt["amount_minor"], attempt["currency"]),
                                 capture_method: attempt["capture_method"],
                                 stripe_payment_method_id: attempt["stripe_payment_method_id"],
                                 stripe_customer_id: attempt["stripe_customer_id"].to_s,
                                 created_at: attempt["created_at"].to_s, payment_type: attempt["payment_type"].to_s,
                                 recurring: attempt["recurring"].to_s)
      end

      def topup_proto(topup)
        currency = topup["currency"]
        V1::Topup.new(id: topup["id"], wallet_id: topup["wallet_id"], amount: minor(topup["amount_minor"], currency),
                      status: topup["status"], payment_attempt_id: topup["payment_attempt_id"],
                      journal_id: topup["journal_id"].to_s, method: topup["method"], bank_name: topup["bank_name"].to_s,
                      bank_last4: topup["bank_last4"].to_s, advanced: minor(topup["advanced_minor"], currency),
                      expected_on: topup["expected_on"].to_s, auto: topup["auto"], created_at: topup["created_at"].to_s)
      end
    end
  end
end
