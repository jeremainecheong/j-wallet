# frozen_string_literal: true

module Mutations
  # Links a bank account for top-ups. The buyer has just agreed that J-Wallet
  # may take the top-ups they ask for from it; calling this records that.
  class LinkBankAccount < BankMutation
    description "Link a bank account"

    argument :stripe_payment_method_id, String,
             required: true, description: "From Stripe's bank step, or a Stripe test id such as pm_usBankAccount_success"
    argument :idempotency_key, String, required: true, description: "One per account being linked; reuse it to retry"

    field :bank_account_id, ID
    field :errors, [Types::UserErrorType], null: false

    def resolve(stripe_payment_method_id:, idempotency_key:)
      buyer_id = buyer_id!
      return failure("INVALID", "stripePaymentMethodId must start with pm_") unless stripe_payment_method_id.start_with?("pm_")
      return failure("INVALID", "idempotencyKey must be 1 to 64 letters, digits or dashes") unless key?(idempotency_key)

      account = context.fetch(:saved_cards).link_bank(
        buyer_id:, payment_method_id: stripe_payment_method_id, key: idempotency_key,
        ip_address: context.fetch(:address), user_agent: context.fetch(:user_agent)
      )
      { bank_account_id: account.fetch("id"), errors: [] }
    rescue SavedCardWorkflows::CardRefused => e
      failure("BANK_ACCOUNT_REFUSED", e.message)
    rescue SavedCardWorkflows::StillSaving, Temporalio::Error
      failure("RETRY", "Your bank is taking a while. Try again; the account will not be linked twice.")
    end

    private

    # It becomes part of a workflow id.
    def key?(value) = value.match?(/\A[\w-]{1,64}\z/)

    def failure(code, message) = { bank_account_id: nil, errors: [user_error(code, message)] }
  end
end
