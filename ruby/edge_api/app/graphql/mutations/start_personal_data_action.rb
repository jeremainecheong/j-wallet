# frozen_string_literal: true

module Mutations
  # Step 1 of downloading or deleting: core mails a code for that one action.
  class StartPersonalDataAction < PersonalDataMutation
    description "Email a code that confirms a download of the buyer's data or the end of their account"

    argument :action, Types::PersonalDataActionEnum, required: true

    field :confirmation_id, ID, description: "Pass on with the code"
    field :dev_code, String, description: "Sandbox only: the code, so the page can fill it in"
    field :errors, [Types::UserErrorType], null: false

    def resolve(action:)
      request = Jwallet::Core::V1::StartPersonalDataActionRequest.new(buyer_id: buyer_id!, action:)
      ask(:confirmation_code, :start_personal_data_action, request) do |started|
        { confirmation_id: started.confirmation_id, dev_code: context[:show_sign_in_codes] ? started.code : nil, errors: [] }
      end
    end
  end
end
