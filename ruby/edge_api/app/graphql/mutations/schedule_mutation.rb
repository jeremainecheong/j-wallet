# frozen_string_literal: true

module Mutations
  # Shared by the planned payment mutations. Nothing moves when one is made or
  # changed, so each answers with the planned payment alone.
  class ScheduleMutation < BaseMutation
    CURRENCY = "USD"

    field :schedule, Types::ScheduleType, description: "The planned payment afterwards"
    field :errors, [Types::UserErrorType], null: false

    private

    def wallet_id = @wallet_id ||= Checkout.wallet_id(core, buyer_id: buyer_id!, currency: CURRENCY, deadline: core_deadline)

    def answering
      { errors: [], schedule: yield.schedule }
    rescue Wallets::Invalid => e
      { errors: [user_error("INVALID", e.message)] }
    rescue Recipients::Refused => e
      { errors: [user_error(e.code, e.message)] }
    rescue GRPC::Aborted, GRPC::Unavailable, GRPC::DeadlineExceeded
      { errors: [user_error("RETRY", "We could not confirm this. Try again; it will not happen twice.")] }
    rescue GRPC::BadStatus => e
      refusal = Kyc.refusal(e) || Schedules.refusal(e) or raise
      { errors: [user_error(*refusal)] }
    end
  end
end
