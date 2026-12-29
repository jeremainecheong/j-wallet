# frozen_string_literal: true

module Mutations
  # Step 2 of downloading. The file comes in the answer rather than behind a
  # link, so there is no address that opens it.
  class DownloadPersonalData < PersonalDataMutation
    description "Everything we hold about the buyer, as a JSON file"

    argument :confirmation_id, ID, required: true
    argument :code, String, required: true

    field :file, String, description: "The file's content"
    field :errors, [Types::UserErrorType], null: false

    def resolve(confirmation_id:, code:)
      ask(:verify_sign_in, :download_personal_data, confirmed(confirmation_id, code)) do |found|
        { file: Zlib.gunzip(found.file).force_encoding(Encoding::UTF_8), errors: [] }
      end
    end
  end
end
