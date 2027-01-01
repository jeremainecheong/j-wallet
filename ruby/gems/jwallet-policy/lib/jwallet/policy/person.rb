# frozen_string_literal: true

module Jwallet
  module Policy
    # Somebody with a role, and the shop or console they are at. Which person
    # it is makes no difference to any rule, so there is one of these for each
    # role, made when the process starts and shared by all threads.
    #
    # Rules only change with a release, so an answer that needs no context never
    # changes either. Each is worked out by Cedar once and then remembered.
    class Person
      attr_reader :role

      def initialize(kind, role_kind, role, groups, place, rules: Rules.current)
        @rules = rules
        @role = role
        @principal = CedarPolicy::EntityUid.new(kind, "someone")
        @resource = CedarPolicy::EntityUid.new(place[:type], place[:id])
        role_uid = { type: role_kind, id: role }
        @entities = CedarPolicy::Entities.new(
          [{ uid: @principal, parents: [role_uid] }, { uid: role_uid, parents: groups.map { { type: role_kind, id: it } } },
           { uid: @resource, attrs: place.fetch(:attrs, {}) }], schema: rules.schema
        )
        @answers = {}
      end

      # context: what the action's rules want to know besides, by the names in the schema.
      def may?(action, **context)
        return decide(action, **context).allow? if context.any?

        @answers.fetch(action) { @answers[action] = decide(action).allow? }
      end

      # The rules behind the answer: those that permit, or those that forbid.
      # None means that no rule permits it.
      def because(action, **context) = decide(action, **context).diagnostics.reason.sort

      def permissions = PERMISSIONS.select { may?(it) }

      private

      def decide(action, **context) = @rules.decide(@principal, action, @resource, @entities, context.compact)
    end
  end
end
