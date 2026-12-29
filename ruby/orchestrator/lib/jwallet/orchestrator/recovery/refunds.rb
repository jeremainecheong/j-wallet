# frozen_string_literal: true

require_relative "sweeper"

module Jwallet
  module Orchestrator
    module Recovery
      # Card refunds core still has as PENDING. Wallet refunds complete inside
      # core and are never pending.
      class Refunds < Sweeper
        activity_name "RecoverRefunds"

        REFUNDS = Sequel[:payments][:refunds]
        PAYMENTS = Sequel[:payments][:payments]

        private

        def key = Sequel[:refunds][:id]

        def unfinished(min_age)
          db[REFUNDS].join(PAYMENTS, id: :payment_id)
                     .where(Sequel[:refunds][:status] => "PENDING", Sequel[:payments][:method] => "CARD")
                     .where(older_than(Sequel[:refunds][:created_at], min_age))
                     .select(Sequel[:refunds][:id], Sequel[:refunds][:amount], Sequel[:refunds][:currency],
                             Sequel[:refunds][:reason], Sequel[:payments][:stripe_payment_intent_id])
        end

        def resume(row)
          start("RefundWorkflow", { "refund_id" => row[:id], "payment_intent_id" => row[:stripe_payment_intent_id],
                                    "amount_minor" => row[:amount], "currency" => row[:currency],
                                    "reason" => row[:reason] }, id: "refund-#{row[:id]}")
        end
      end
    end
  end
end
