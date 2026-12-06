# frozen_string_literal: true

# The merchant-facing payout: one transfer of the merchant's whole available
# balance to their Stripe account and on to their bank. status is pending
# (recorded, not yet sent), in_transit (sent to Stripe), paid, failed (the
# money comes back to available as "released"). components lists the
# captures, fees, refunds and releases it is made of, so a bank deposit can
# be matched to the payout and explained (MaplePay guide, chapter 03).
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
      "created" => payout.created_at.presence && Time.iso8601(payout.created_at).to_i
    }
  end

  def with_components(explained)
    call(explained.payout).merge(
      "components" => explained.components.map do |c|
        { "kind" => c.kind, "amount" => c.amount_minor, "source_type" => c.reference_type, "source" => c.reference_id }
      end,
      "reconciled" => explained.complete
    )
  end
end
