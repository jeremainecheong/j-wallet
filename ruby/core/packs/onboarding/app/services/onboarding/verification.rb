# frozen_string_literal: true

module Onboarding
  # Reads a normalized Stripe account snapshot (see Onboarding.apply_account)
  # and names where verification stands. Stripe's account is evidence: this
  # summarizes it for people, and Eligibility turns it into decisions.
  module Verification
    STATUSES = %w[ACCOUNT_PENDING ACTION_REQUIRED VERIFICATION_PENDING VERIFIED RESTRICTED REJECTED].freeze
    PENDING_REASONS = %w[requirements.pending_verification under_review].freeze

    module_function

    def status(snapshot, requested_capabilities)
      requirements = snapshot.fetch("requirements")
      disabled_reason = requirements["disabled_reason"].to_s
      return "REJECTED" if disabled_reason.start_with?("rejected.")
      # Before the merchant finishes Stripe's form, everything is "due".
      return "ACTION_REQUIRED" unless snapshot["details_submitted"]
      return "VERIFICATION_PENDING" if PENDING_REASONS.include?(disabled_reason)
      return "RESTRICTED" if !disabled_reason.empty? || requirements.fetch("past_due").any?
      return "ACTION_REQUIRED" if requirements.fetch("currently_due").any?

      capability_status(snapshot, requested_capabilities)
    end

    def capability_status(snapshot, requested_capabilities)
      statuses = requested_capabilities.map { |name| snapshot.fetch("capabilities")[name] || "inactive" }
      return "VERIFIED" if statuses.all?("active") && snapshot["payouts_enabled"]
      return "VERIFICATION_PENDING" if statuses.include?("pending") || requirements_pending?(snapshot)

      "RESTRICTED"
    end

    def requirements_pending?(snapshot) = snapshot.fetch("requirements").fetch("pending_verification").any?

    # What the merchant must provide next: Stripe's requirement names only,
    # never the evidence itself.
    def next_actions(snapshot)
      return [] unless snapshot

      requirements = snapshot.fetch("requirements")
      (requirements.fetch("past_due") + requirements.fetch("currently_due")).uniq
    end
  end
end
