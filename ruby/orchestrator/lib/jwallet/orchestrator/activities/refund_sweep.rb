# frozen_string_literal: true

require "temporalio/activity"
require_relative "../../orchestrator"

module Jwallet
  module Orchestrator
    module Activities
      # Lists card refunds that core committed as PENDING some minutes ago, as
      # RefundWorkflow inputs, so the sweeper can restart workflows whose start
      # was lost. Read only. Refunds older than MAX_AGE are left to
      # reconciliation (RefundWorkflow gives up after 30 days).
      class ListPendingCardRefunds < Temporalio::Activity::Definition
        activity_name "ListPendingCardRefunds"

        REFUNDS = Sequel[:payments][:refunds]
        PAYMENTS = Sequel[:payments][:payments]
        MAX_AGE = 29 * 24 * 3600
        LIMIT = 500

        def initialize(db: nil)
          super()
          @db = db
        end

        # input: min_age_seconds
        def execute(input)
          min_age = Integer(input.fetch("min_age_seconds", 300))
          rows(min_age).map do |row|
            { "refund_id" => row[:id], "payment_intent_id" => row[:stripe_payment_intent_id],
              "amount_minor" => row[:amount], "currency" => row[:currency], "reason" => row[:reason] }
          end
        end

        private

        def rows(min_age)
          db = @db || Orchestrator.db
          db[REFUNDS].join(PAYMENTS, id: :payment_id)
                     .where(Sequel[:refunds][:status] => "PENDING", Sequel[:payments][:method] => "CARD")
                     .where { Sequel[:refunds][:created_at] < Sequel.lit("now() - ?::INTERVAL", "#{min_age} seconds") }
                     .where { Sequel[:refunds][:created_at] > Sequel.lit("now() - ?::INTERVAL", "#{MAX_AGE} seconds") }
                     .order(Sequel[:refunds][:created_at]).limit(LIMIT)
                     .select(Sequel[:refunds][:id], Sequel[:refunds][:amount], Sequel[:refunds][:currency],
                             Sequel[:refunds][:reason], Sequel[:payments][:stripe_payment_intent_id])
                     .all
        end
      end
    end
  end
end
