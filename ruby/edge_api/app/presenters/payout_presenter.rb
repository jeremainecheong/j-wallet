# frozen_string_literal: true

# The merchant-facing payout: one transfer from the merchant's available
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

  METHODS = { PAYOUT_METHOD_STANDARD: "standard", PAYOUT_METHOD_INSTANT: "instant" }.freeze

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
      **speed(payout), **steps(payout)
    }
  end

  # How it travels and what that costs. amount is what reaches the bank; the
  # fee comes off the balance on top of it. requested_method differs from
  # method when an instant payout had to go the standard way, for free.
  def speed(payout)
    {
      "method" => METHODS.fetch(payout["method"], "standard"),
      "requested_method" => METHODS.fetch(payout.requested_method, "standard"),
      "automatic" => !payout.requested, "fee" => payout.fee_minor, "waived_fee" => payout.waived_fee_minor,
      "bank_name" => payout.bank_name.presence, "bank_last4" => payout.bank_last4.presence
    }
  end

  # arrival_date is the bank's estimate.
  def steps(payout)
    { "sent_at" => unix(payout.sent_at), "arrival_date" => unix(payout.estimated_arrival), "paid_at" => unix(payout.paid_at),
      "failed_at" => unix(payout.failed_at), "released_at" => unix(payout.released_at) }
  end

  def unix(time) = time.presence && Time.iso8601(time).to_i

  def with_components(explained)
    call(explained.payout).merge(
      "components" => explained.components.map do |c|
        { "kind" => c.kind, "amount" => c.amount_minor, "source_type" => c.reference_type, "source" => c.reference_id }
      end,
      "reconciled" => explained.complete
    )
  end
end
