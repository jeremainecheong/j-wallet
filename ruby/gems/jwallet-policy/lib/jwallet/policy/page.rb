# frozen_string_literal: true

module Jwallet
  module Policy
    # docs/permissions.md: the answers to every question the rules can be
    # asked, so that a change of the rules shows in review as a change of who
    # may do what. page_spec fails while the page is not up to date.
    module Page
      TEAM = PERMISSIONS + %w[team.belong]

      module_function

      def text
        <<~MARKDOWN
          # Who may do what

          Written by `make permissions` from the rules in `ruby/gems/jwallet-policy/rules`. Do not edit it: change the rules, run that,
          and the difference here is what the change does. Why it works this way: [0033](architecture/0033-who-may-do-what-is-in-one-place.md).

          ## A shop's team

          #{table(TEAM, TEAM_ROLES.keys) { |role, action| member(role, true, action) }}

          At a shop that jwallet has stopped, only this is left:

          #{table(%w[business.view], TEAM_ROLES.keys) { |role, action| member(role, false, action) }}

          ## jwallet's staff

          Everybody who can sign in to the console may look.

          #{table(%w[console.act console.administer], STAFF_ROLES.keys) { |role, action| Policy.staff(role).may?(action) }}

          ## What each permission is enough for

          `till/refunds#create` is a page or button as Rails names it. One that stands in two places needs only one of them.

          #{sections}
        MARKDOWN
      end

      def member(role, shop_active, action) = Policy.member(role, shop_active:).may?(action)

      def table(actions, roles)
        rows = actions.map { |action| ["`#{action}`", *roles.map { |role| yield(role, action) ? "yes" : "" }] }
        [["", *roles.map(&:capitalize)], ["---"] * (roles.size + 1), *rows].map { "| #{it.join(' | ')} |" }.join("\n")
      end

      def sections
        actions = Rules.current.actions_by_permission
        (TEAM + %w[console.act console.administer]).map do |permission|
          "**#{permission}**: #{actions.fetch(permission).map { "`#{it}`" }.join(', ')}"
        end.join("\n\n")
      end
      private_class_method :member, :table, :sections
    end
  end
end
