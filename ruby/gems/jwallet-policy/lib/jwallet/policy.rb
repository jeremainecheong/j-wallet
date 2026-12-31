# frozen_string_literal: true

require "cedar_policy"
require_relative "policy/rules"
require_relative "policy/person"

module Jwallet
  # Who may do what, for people: a shop's team and jwallet's own staff. The
  # rules are in rules/*.cedar, and nowhere else.
  #
  #   Jwallet::Policy.member("CASHIER").may?("till/refunds#create")                       # => false
  #   Jwallet::Policy.member("OWNER", shop_active: false).may?("payments.manage")         # => false
  #   Jwallet::Policy.staff("ADMIN").may?("audit.read")                                   # => true
  #
  # The answer is worked out in this process, with no call to another service.
  # Whoever asks has to know the role for certain: core reads it in the
  # transaction it protects, edge_api asks core.
  #
  # An action the rules do not know raises UnknownAction, so a typing mistake
  # refuses everybody loudly instead of letting somebody through.
  module Policy
    class Error < StandardError; end
    class UnknownAction < Error; end
    # The rules cannot be read, or one of them failed while it was asked.
    class Broken < Error; end

    # Role => the groups it is in, which rules/team.cedar speaks of.
    TEAM_ROLES = {
      "OWNER" => %w[TEAM THE_OFFICE RUNS_THE_BUSINESS],
      "ADMIN" => %w[TEAM THE_OFFICE RUNS_THE_BUSINESS],
      "DEVELOPER" => %w[TEAM THE_OFFICE],
      "SUPPORT" => %w[TEAM THE_OFFICE],
      "VIEWER" => %w[TEAM THE_OFFICE],
      "MANAGER" => %w[TEAM AT_THE_TILL],
      "CASHIER" => %w[TEAM AT_THE_TILL]
    }.freeze
    STAFF_ROLES = { "VIEWER" => [], "OPERATOR" => %w[ACTS], "ADMIN" => %w[ACTS] }.freeze

    # What the dashboard is told a person has, to hide what they cannot use.
    PERMISSIONS = %w[business.view till.sell location.run payments.manage payouts.manage developers.manage customers.manage
                     account.manage team.manage billing.manage owners.manage].freeze

    module_function

    # Somebody on a shop's team. shop_active: whether the shop they are looking
    # at is, or nil when the question is about their business as a whole. A
    # role nobody knows may do nothing.
    def member(role, shop_active: nil) = MEMBERS.fetch([role, shop_active]) { stranger(shop_active) }

    # Somebody who works at jwallet.
    def staff(role) = STAFF.fetch(role) { Person.new("Staff", "StaffRole", role, [], CONSOLE) }

    # The team roles that may, for a question about everyone at once.
    def team_roles_that_may(action) = TEAM_ROLES.keys.select { member(it).may?(action) }

    def stranger(shop_active) = Person.new("Member", "Role", "UNKNOWN", [], SHOPS.fetch(shop_active))
    private_class_method :stranger

    CONSOLE = { type: "Console", id: "console" }.freeze
    SHOPS = { nil => { type: "Organisation", id: "theirs" }, true => { type: "Merchant", id: "active", attrs: { active: true } },
              false => { type: "Merchant", id: "stopped", attrs: { active: false } } }.freeze
    MEMBERS = TEAM_ROLES.to_a.product(SHOPS.to_a).to_h do |(role, groups), (active, shop)|
      [[role, active], Person.new("Member", "Role", role, groups, shop)]
    end.freeze
    STAFF = STAFF_ROLES.to_h { |role, groups| [role, Person.new("Staff", "StaffRole", role, groups, CONSOLE)] }.freeze
    private_constant :CONSOLE, :SHOPS, :MEMBERS, :STAFF
  end
end
