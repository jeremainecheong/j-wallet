# frozen_string_literal: true

module Accounts
  # Role checks. Run inside the transaction they protect. The actions are those
  # in ruby/gems/jwallet-policy/rules/actions.cedarschema.
  module Access
    module_function

    # The user's role in the organisation. The shared lock makes a concurrent
    # role change or removal wait, so the answer holds until commit.
    def role!(db, user_id:, organisation_id:)
      Jwallet::Shared::Db.require_transaction!(db)
      missing = NotFound.new("organisation not found")
      raise missing unless [user_id, organisation_id].all? { Jwallet::Shared::Ids.uuid?(it) }

      db[MEMBERSHIPS].where(user_id:, organisation_id:).for_share.get(:role) or raise missing
    end

    def require!(db, action, user_id:, organisation_id:)
      role = role!(db, user_id:, organisation_id:)
      return role if Roles.may?(role, action)

      raise NotAllowed, "your role does not allow this; ask an owner or admin"
    end
  end
end
