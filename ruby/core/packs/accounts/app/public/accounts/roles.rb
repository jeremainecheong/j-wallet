# frozen_string_literal: true

module Accounts
  # What each role may do. Everyone in an organisation may read its payments,
  # balances and team list; the permissions below are for changes.
  #
  # A developer can create API keys, and a key can do anything the API can,
  # so developers may manage payments too: pretending otherwise would be a
  # rule that one extra click gets around. Paying the shop's balance out
  # (payouts.manage) is not in the API, so that one is for owners and admins.
  module Roles
    PERMISSIONS = {
      "OWNER" => %w[payments.manage payouts.manage developers.manage account.manage team.manage billing.manage],
      "ADMIN" => %w[payments.manage payouts.manage developers.manage account.manage team.manage billing.manage],
      "DEVELOPER" => %w[payments.manage developers.manage],
      "SUPPORT" => %w[payments.manage],
      "VIEWER" => []
    }.freeze

    module_function

    def permissions(role) = PERMISSIONS.fetch(role)

    def validate!(role)
      return role if PERMISSIONS.key?(role)

      raise InvalidRequest, "role must be one of #{PERMISSIONS.keys.join(', ').downcase}"
    end

    # Only owners may make, change or remove owners.
    def may_assign?(actor_role, role) = role != "OWNER" || actor_role == "OWNER"
  end
end
