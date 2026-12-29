# frozen_string_literal: true

module Jwallet
  module Demo
    # Stripe makes card money available two days after a charge, and bank money when it arrives. In the real
    # app the reconciliation service mirrors Stripe's list and core settles
    # from the mirror; history cannot wait for either, so this copies each
    # charge across on the morning it became available and settles it then.
    class Settlement
      # Card payments, bank payments, and the entries that undo bank payments that bounced.
      TYPES = %w[charge payment payment_failure_refund].freeze
      MIRROR = Sequel[:recon][:stripe_balance_txns]

      def initialize(actions)
        @actions = actions
        @waiting = []
        @read_through = 0
      end

      def settle
        now = Timeline.moment.to_i
        TYPES.each do |type|
          @waiting.concat(@actions.stripe.all("balance_transactions", { type:, created: { gte: @read_through, lt: now } }))
        end
        @read_through = now
        due, @waiting = @waiting.partition { |txn| txn["available_on"] <= now }
        return if due.empty?

        @actions.admin[MIRROR].insert_conflict.multi_insert(due.map { |txn| row(txn) })
        Payments::StripeSettlements.post_available(@actions.db, limit: 10_000)
      end

      private

      def row(txn)
        {
          stripe_txn_id: txn["id"], type: txn["type"], source_id: txn["source"], amount: txn["amount"], fee: txn["fee"],
          net: txn["net"], currency: txn["currency"], status: "available", available_on: Time.at(txn["available_on"]),
          created: Time.at(txn["created"]), reporting_category: txn["reporting_category"], stripe_account: "platform"
        }
      end
    end
  end
end
