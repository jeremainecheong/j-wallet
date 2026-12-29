# frozen_string_literal: true

module Accounts
  # What each role may do. business.view is reading: payments, balances and the
  # team list. The other permissions are for changes. Cashiers only have the
  # till, so someone hired for a Saturday does not see what the shop earns.
  #
  # A manager runs what happens at the counter (location.run): the till's staff
  # and their hours, its days, and refunds of what it sold. They and cashiers
  # can be kept to some locations (Accounts::Reach).
  #
  # A developer can create API keys, and a key can do anything the API can,
  # so developers may manage payments too: pretending otherwise would be a
  # rule that one extra click gets around. Paying the shop's balance out
  # (payouts.manage) is not in the API, so that one is for owners and admins.
  #
  # customers.manage is seeing who the customers are, notes about them and
  # thanking one of them. Developers have no need of people's addresses.
  module Roles
    PERMISSIONS = {
      "OWNER" => %w[business.view till.sell payments.manage payouts.manage developers.manage
                    customers.manage account.manage team.manage billing.manage],
      "ADMIN" => %w[business.view till.sell payments.manage payouts.manage developers.manage
                    customers.manage account.manage team.manage billing.manage],
      "DEVELOPER" => %w[business.view till.sell payments.manage developers.manage],
      "SUPPORT" => %w[business.view till.sell payments.manage customers.manage],
      "VIEWER" => %w[business.view],
      "MANAGER" => %w[till.sell location.run],
      "CASHIER" => %w[till.sell]
    }.freeze
    # The others see the whole business, so keeping them to a place would be pretending.
    AT_LOCATIONS = %w[MANAGER CASHIER].freeze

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
