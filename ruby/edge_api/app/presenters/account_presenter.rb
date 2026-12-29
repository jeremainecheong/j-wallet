# frozen_string_literal: true

# Shapes core's Onboarding into the merchant API's "account" object: whether
# the merchant can take payments and receive payouts, and what Stripe still
# needs from them.
module AccountPresenter
  STATUSES = {
    "NOT_SUBMITTED" => "not_submitted", "ACCOUNT_PENDING" => "pending", "ACTION_REQUIRED" => "action_required",
    "VERIFICATION_PENDING" => "verification_pending", "VERIFIED" => "verified", "RESTRICTED" => "restricted",
    "REJECTED" => "rejected"
  }.freeze

  module_function

  def call(merchant_id, onboarding)
    eligibility = onboarding.eligibility.to_h { |e| [e.product, e] }
    {
      "id" => merchant_id, "object" => "account", "livemode" => onboarding.livemode,
      "onboarding_status" => STATUSES.fetch(onboarding.verification_status, onboarding.verification_status.downcase),
      "charges_enabled" => eligible?(eligibility["accept_payments"]),
      "payouts_enabled" => eligible?(eligibility["receive_payouts"]),
      "requirements" => {
        "currently_due" => onboarding.next_actions.to_a,
        "current_deadline" => onboarding.current_deadline.zero? ? nil : onboarding.current_deadline,
        "disabled_reasons" => onboarding.eligibility.flat_map { |e| e.reasons.to_a }.uniq
      },
      "restrictions" => onboarding.restrictions.reject(&:lifted).map { |r| { "product" => r.product, "reason" => r.reason } }
    }
  end

  def eligible?(product) = product ? product.eligible : false
end
