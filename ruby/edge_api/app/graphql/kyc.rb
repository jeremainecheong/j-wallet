# frozen_string_literal: true

# Buyer KYC reads, as calls to core's IdentityService, and why core would not
# move money for a buyer: their limits, or a fraud check.
module Kyc
  V1 = Jwallet::Core::V1

  # Core's error-code trailer for a refused transfer or top-up => user error code.
  REFUSALS = {
    "verification_required" => "VERIFICATION_REQUIRED",
    "buyer_restricted" => "LIMIT_EXCEEDED",
    "send_limit_exceeded" => "LIMIT_EXCEEDED",
    "topup_limit_exceeded" => "LIMIT_EXCEEDED",
    "balance_limit_exceeded" => "LIMIT_EXCEEDED",
    "recipient_balance_limit_exceeded" => "LIMIT_EXCEEDED",
    "too_many_bank_topups" => "LIMIT_EXCEEDED",
    "funds_not_cleared" => "FUNDS_NOT_CLEARED",
    "money_owed" => "MONEY_OWED",
    "bank_account_blocked" => "BANK_ACCOUNT_REFUSED",
    "under_review" => "UNDER_REVIEW",
    "stopped_for_safety" => "STOPPED",
    "check_unavailable" => "TRY_LATER"
  }.freeze

  module_function

  def find(core, buyer_id:, deadline:)
    core.identity.get_buyer_identity(V1::GetBuyerIdentityRequest.new(buyer_id:), deadline:)
  end

  # [user error code, message] when core refused because of the buyer's KYC
  # tier or limits; nil for any other refusal. Core's message says which
  # limit and how much is left, in words meant for the buyer.
  def refusal(error)
    code = REFUSALS[error.metadata.to_h["error-code"]]
    code && [code, error.details]
  end
end
