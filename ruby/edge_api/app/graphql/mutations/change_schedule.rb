# frozen_string_literal: true

module Mutations
  # Pauses, resumes, skips or stops a planned payment.
  class ChangeSchedule < ScheduleMutation
    description "Pause or resume a planned payment, leave out one date, or stop it for good"

    argument :id, ID, required: true
    argument :change, Types::ScheduleChangeEnum, required: true
    argument :skip_on, GraphQL::Types::ISO8601Date, required: false, description: "SKIP: the date to leave out"

    def resolve(id:, change:, skip_on: nil)
      answering do
        core.schedules.change_schedule(
          Jwallet::Core::V1::ChangeScheduleRequest.new(wallet_id:, schedule_id: id, change: :"SCHEDULE_CHANGE_#{change}",
                                                       skip_on: skip_on&.iso8601.to_s), deadline: core_deadline
        )
      end
    end
  end
end
