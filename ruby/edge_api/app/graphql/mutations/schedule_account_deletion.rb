# frozen_string_literal: true

module Mutations
  # Step 2 of deleting. The account goes after two weeks, unless the buyer
  # takes it back.
  class ScheduleAccountDeletion < PersonalDataMutation
    description "Delete the account in two weeks"

    argument :confirmation_id, ID, required: true
    argument :code, String, required: true

    field :personal_data, Types::PersonalDataType
    field :errors, [Types::UserErrorType], null: false

    def resolve(confirmation_id:, code:)
      ask(:verify_sign_in, :schedule_account_deletion, confirmed(confirmation_id, code)) do |now|
        { personal_data: PersonalData.standing(now), errors: [] }
      end
    end
  end
end
