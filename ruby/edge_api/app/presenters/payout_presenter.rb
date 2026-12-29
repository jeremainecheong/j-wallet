# frozen_string_literal: true

# The merchant-facing payout: one transfer of the merchant's whole available
# balance to their Stripe account and on to their bank. status is pending
# (recorded, not yet sent), in_transit (sent to Stripe), paid, failed (the
# money comes back to available as "released"). components are the ledger
# movements it claimed; summary and transactions say the same in sales, fees,
# refunds and disputes, so a bank deposit can be matched to the payout and
# explained (MaplePay guide, chapter 03).
module PayoutPresenter
  STATUSES = {
    PAYOUT_STATUS_PENDING: "pending", PAYOUT_STATUS_TRANSFERRED: "in_transit", PAYOUT_STATUS_PAID: "paid",
    PAYOUT_STATUS_FAILED: "failed", PAYOUT_STATUS_RELEASED: "released"
  }.freeze

  module_function

  def call(payout)
    {
      "id" => payout.id,
      "object" => "payout",
      "amount" => payout.amount.amount_minor,
      "currency" => payout.amount.currency.downcase,
      "status" => STATUSES.fetch(payout.status, payout.status.to_s.downcase),
      "component_count" => payout.component_count,
      "destination" => payout.stripe_account_id.presence,
      "failure_code" => payout.failure_code.presence,
      "created" => unix(payout.created_at),
      "paid_at" => unix(payout.paid_at)
    }
  end

  def unix(iso8601) = iso8601.presence && Time.iso8601(iso8601).to_i

  def transaction(line, currency)
    {
      "id" => line.id,
      "object" => "payout_transaction",
      "type" => line.type,
      "amount" => line.amount_minor,
      "fee" => line.fee_minor,
      "net" => line.net_minor,
      "currency" => currency.downcase,
      "order" => line.order_id.presence,
      "merchant_reference" => line.merchant_reference,
      "source" => line.source_id.presence,
      "created" => unix(line.created_at)
    }
  end

  def with_components(explained)
    call(explained.payout).merge(
      "components" => explained.components.map do |c|
        { "kind" => c.kind, "amount" => c.amount_minor, "source_type" => c.reference_type, "source" => c.reference_id }
      end,
      "reconciled" => explained.complete && adds_up?(explained),
      "summary" => summary(explained.summary)
    )
  end

  def summary(summary)
    {
      "payments" => summary.payments_minor, "fees" => summary.fees_minor, "refunds" => summary.refunds_minor,
      "rewards" => summary.rewards_minor,
      "disputes" => summary.disputes_minor, "held" => summary.held_minor, "other" => summary.other_minor,
      "payment_count" => summary.payment_count, "transaction_count" => summary.transaction_count
    }
  end

  def adds_up?(explained)
    parts = summary(explained.summary).except("payment_count", "transaction_count")
    parts.values.sum == explained.payout.amount.amount_minor
  end
end
