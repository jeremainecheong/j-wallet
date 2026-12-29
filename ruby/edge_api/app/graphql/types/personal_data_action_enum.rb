# frozen_string_literal: true

module Types
  # What needs a code from the buyer's inbox even when they are signed in.
  class PersonalDataActionEnum < BaseEnum
    graphql_name "PersonalDataAction"

    value "DOWNLOAD", "Download everything we hold about the buyer", value: "download"
    value "DELETE", "Delete the account", value: "delete"
  end
end
