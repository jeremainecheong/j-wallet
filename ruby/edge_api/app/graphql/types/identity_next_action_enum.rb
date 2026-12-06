# frozen_string_literal: true

module Types
  # What the buyer should do next to raise their limits.
  class IdentityNextActionEnum < BaseEnum
    graphql_name "IdentityNextAction"

    value "SUBMIT_PROFILE", "Add a name and country"
    value "VERIFY_IDENTITY", "Verify an identity document"
    value "WAIT", "A check is being processed"
    value "NONE", "Nothing: the buyer is verified"
  end
end
