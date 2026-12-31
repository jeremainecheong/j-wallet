# frozen_string_literal: true

module Accounts
  # The roles somebody on a team can have. What each may do is in the rules of
  # jwallet-policy (ruby/gems/jwallet-policy/rules/team.cedar), not here.
  module Roles
    ALL = Jwallet::Policy::TEAM_ROLES.keys.freeze
    # The others see the whole business, so keeping them to a place would be pretending.
    AT_LOCATIONS = Jwallet::Policy::TEAM_ROLES.select { |_, groups| groups.include?("AT_THE_TILL") }.keys.freeze

    module_function

    def may?(role, action) = Jwallet::Policy.member(role).may?(action)
    # What the dashboard is told, to hide what somebody cannot use.
    def permissions(role) = Jwallet::Policy.member(role).permissions

    def validate!(role)
      return role if ALL.include?(role)

      raise InvalidRequest, "role must be one of #{ALL.join(', ').downcase}"
    end

    # Whether actor_role may make, change or remove somebody with this role.
    def may_assign?(actor_role, role) = role != "OWNER" || may?(actor_role, "team.change_owner")
  end
end
