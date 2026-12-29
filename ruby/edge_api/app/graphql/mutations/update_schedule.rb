# frozen_string_literal: true

module Mutations
  # Changes what a planned payment moves.
  class UpdateSchedule < ScheduleMutation
    description "Change the amount or note of a planned payment, from its next date on"

    argument :id, ID, required: true
    argument :amount_minor, GraphQL::Types::BigInt, required: true, description: "In cents"
    argument :note, String, required: false, description: "Up to 80 characters; left out, there is none"

    def resolve(id:, amount_minor:, note: nil)
      answering do
        amount_minor = Wallets.money!(amount_minor, CURRENCY).amount_minor
        request = Jwallet::Core::V1::UpdateScheduleRequest.new(wallet_id:, schedule_id: id, amount_minor:, note: note.to_s)
        core.schedules.update_schedule(request, deadline: core_deadline)
      end
    end
  end
end
