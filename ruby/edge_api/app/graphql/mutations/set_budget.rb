# frozen_string_literal: true

module Mutations
  # Sets, changes or removes a monthly budget.
  class SetBudget < BaseMutation
    CURRENCY = "USD"

    description "Set what to spend in a month, on everything or at one shop. We tell the buyer at 80% and 100%, and stop nothing"

    argument :merchant_id, ID, required: false, description: "Leave out for everything"
    argument :amount_minor, GraphQL::Types::BigInt, required: true, description: "In cents; 0 removes the budget"
    argument :time_zone, String, required: true, description: 'Such as "Asia/Singapore"; a month starts at midnight there'

    field :errors, [Types::UserErrorType], null: false

    def resolve(amount_minor:, time_zone:, merchant_id: nil)
      wallet_id = Checkout.wallet_id(core, buyer_id: buyer_id!, currency: CURRENCY, deadline: core_deadline)
      # One past any real budget: core says how large one may be.
      amount_minor = amount_minor.clamp(-1, 1 << 53)
      core.spending.set_budget(Jwallet::Core::V1::SetBudgetRequest.new(wallet_id:, merchant_id:, amount_minor:, time_zone:),
                               deadline: core_deadline)
      { errors: [] }
    rescue GRPC::Aborted, GRPC::Unavailable, GRPC::DeadlineExceeded
      { errors: [user_error("RETRY", "We could not confirm this. Try again.")] }
    rescue GRPC::BadStatus => e
      refusal = Spending.refusal(e) or raise
      { errors: [user_error(*refusal)] }
    end
  end
end
