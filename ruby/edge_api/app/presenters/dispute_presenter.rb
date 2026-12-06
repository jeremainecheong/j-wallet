# frozen_string_literal: true

# The merchant-facing dispute (chargeback). status follows Stripe's
# lifecycle; disposition says how it ended (won, lost, accepted). Funds
# movements show what the dispute did to the merchant's money: a hold on the
# disputed amount and a fee when Stripe withdraws it, released if the
# merchant wins and kept if they lose.
module DisputePresenter
  module_function

  def call(dispute)
    {
      "id" => dispute.id,
      "object" => "dispute",
      "payment" => dispute.payment_id.presence,
      "amount" => dispute.amount.amount_minor,
      "currency" => dispute.amount.currency.downcase,
      "reason" => dispute.reason,
      "status" => dispute.status.downcase,
      "disposition" => dispute.disposition.presence&.downcase,
      "evidence" => dispute.evidence.to_h,
      "evidence_details" => {
        "due_by" => epoch(dispute.evidence_due_by), "submitted_at" => epoch(dispute.evidence_submitted_at),
        "has_evidence" => dispute.evidence.to_h.any?
      },
      "funds_movements" => dispute.movements.map { |m| { "kind" => m.kind.downcase, "amount" => m.amount.amount_minor } },
      "created" => epoch(dispute.opened_at),
      "closed_at" => epoch(dispute.closed_at)
    }
  end

  def epoch(iso8601) = iso8601.presence && Time.iso8601(iso8601).to_i
end
