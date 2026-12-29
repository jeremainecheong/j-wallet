# frozen_string_literal: true

module Jwallet
  module Core
    # A card payment attempt as a message, for the services that start one.
    module AttemptProto
      private

      def attempt_proto(attempt)
        V1::CardPaymentAttempt.new(
          attempt_id: attempt["attempt_id"], kind: attempt["kind"], order_id: attempt["order_id"].to_s,
          status: :"CARD_PAYMENT_STATUS_#{attempt['status']}", payment_intent_id: attempt["payment_intent_id"].to_s,
          client_secret: attempt["client_secret"].to_s, capture_method: attempt["capture_method"],
          amount: V1::Money.new(amount_minor: attempt["amount_minor"], currency: attempt["currency"]),
          stripe_payment_method_id: attempt["stripe_payment_method_id"].to_s,
          stripe_customer_id: attempt["stripe_customer_id"].to_s, failure_code: attempt["failure_code"].to_s,
          failure_message: attempt["failure_message"].to_s, buyer_id: attempt["buyer_id"].to_s,
          wallet_id: attempt["wallet_id"].to_s, created_at: attempt["created_at"].to_s,
          payment_type: attempt["payment_type"], recurring: attempt["recurring"].to_s, reward_minor: attempt["reward_minor"].to_i
        )
      end
    end
  end
end
