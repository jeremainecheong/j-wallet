# frozen_string_literal: true

module Mutations
  # Keeps an account that was going to be deleted.
  class CancelAccountDeletion < PersonalDataMutation
    description "Keep the account"

    field :personal_data, Types::PersonalDataType
    field :errors, [Types::UserErrorType], null: false

    def resolve
      ask(:verify_sign_in, :cancel_account_deletion, Jwallet::Core::V1::GetPersonalDataRequest.new(buyer_id: buyer_id!)) do |now|
        { personal_data: PersonalData.standing(now), errors: [] }
      end
    end
  end
end
