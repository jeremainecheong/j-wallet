# frozen_string_literal: true

module Mutations
  # Unlinks a bank account and ends automatic top-ups from it.
  class RemoveBankAccount < BankMutation
    description "Unlink a bank account"

    argument :id, ID, required: true

    field :errors, [Types::UserErrorType], null: false

    def resolve(id:)
      guarded do
        ref = Jwallet::Core::V1::BankAccountRef.new(buyer_id: buyer_id!, bank_account_id: id)
        account = core.bank_topups.remove_bank_account(ref, deadline: core_deadline).bank_account
        detach(account)
        { errors: [] }
      end
    end

    private

    # Core has unlinked it, so it is never used again; Stripe is housekeeping.
    def detach(account)
      context.fetch(:saved_cards).remove(saved_card_id: account.id, payment_method_id: account.stripe_payment_method_id)
    rescue Temporalio::Error => e
      Rails.logger.warn("bank account #{account.id} unlinked but not detached: #{e.message}")
    end
  end
end
