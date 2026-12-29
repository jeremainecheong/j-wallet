# frozen_string_literal: true

module Billing
  # Bills payments beyond a plan's allowance, once per finished period. The
  # count is frozen on the period row before Stripe is told, and the period's
  # id is the Stripe idempotency key, so a retry charges the same amount once.
  class UsageCharges
    def self.overage(plan, payments)
      included = plan["included_payments"]
      included ? [payments - included, 0].max : 0
    end

    def initialize(db)
      @db = db
    end

    # Counts any period that just finished and returns what is still to bill:
    # [{"period_id", "amount", "currency", "description"}].
    def due(account_id)
      account = Accounts.find!(@db, account_id)
      merchant_ids = Accounts.billable_merchant_ids(@db, account_id)
      @db[PERIODS].where(account_id:, status: "CLOSED").order(:starts_at).all.filter_map do |period|
        plan = Catalog.find!(@db, period[:plan_id])
        period = freeze_usage(period, plan, merchant_ids) if period[:payments].nil?
        next if period[:overage_amount].zero?

        { "period_id" => period[:id], "amount" => period[:overage_amount], "currency" => plan["currency"],
          "stripe_customer_id" => account[:stripe_customer_id], "description" => description(period, plan) }
      end
    end

    def billed(period_id:, stripe_invoice_item_id:)
      Jwallet::Shared::Db.transaction(@db) do
        period = @db[PERIODS].where(id: period_id).for_update.first or raise NotFound, "period #{period_id} not found"
        next if period[:stripe_invoice_item_id] == stripe_invoice_item_id
        if period[:status] == "BILLED"
          raise Conflict,
                "period #{period_id} is already billed as #{period[:stripe_invoice_item_id]}"
        end

        @db[PERIODS].where(id: period_id).update(status: "BILLED", stripe_invoice_item_id:)
      end
      nil
    end

    private

    # The first count stands: a concurrent caller finds payments already set.
    def freeze_usage(period, plan, merchant_ids)
      payments = Usage.between(@db, merchant_ids, period[:starts_at], period[:ends_at])["payments"]
      over = UsageCharges.overage(plan, payments)
      amount = over * plan["overage_price"]
      @db[PERIODS].where(id: period[:id], payments: nil)
                  .update(payments:, overage_payments: over, overage_amount: amount, status: amount.zero? ? "BILLED" : "CLOSED")
      @db[PERIODS].where(id: period[:id]).first
    end

    def description(period, plan)
      dates = [period[:starts_at], period[:ends_at]].map { it.getutc.strftime("%-d %b %Y") }.join(" to ")
      "#{period[:overage_payments]} payments over the #{plan['included_payments']} included in #{plan['name']} (#{dates})"
    end
  end
end
