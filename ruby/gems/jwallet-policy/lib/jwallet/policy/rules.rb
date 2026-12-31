# frozen_string_literal: true

module Jwallet
  module Policy
    # The rules as Cedar reads them. Loading checks every rule against the
    # schema, so a service with a rule that makes no sense does not start.
    class Rules
      FOLDER = File.expand_path("../../../rules", __dir__)

      def self.current = @current ||= new(schema: read("actions.cedarschema"), policies: read("team.cedar") + read("staff.cedar"))
      def self.read(name) = File.read(File.join(FOLDER, name))

      attr_reader :schema, :actions

      def initialize(schema:, policies:)
        @schema = CedarPolicy::Schema.new(schema)
        @policies = named(CedarPolicy::PolicySet.new(policies))
        check!
        @actions = @schema.actions.to_h { [it.id, it] }.freeze
        @authorizer = CedarPolicy::Authorizer.new
      rescue CedarPolicy::Error => e
        raise Broken, e.message
      end

      def ids = @policies.map(&:id)

      # Permission => the actions it is enough for, both by name.
      def actions_by_permission
        @schema.action_entities.each_with_object(Hash.new { |all, name| all[name] = [] }) do |action, all|
          action.parents.each { all[it.id] << action.uid.id }
        end.transform_values(&:sort)
      end

      def staff_actions = @schema.actions_for(principal: "Staff", resource: "Console").map(&:id)

      # The same without one rule, to show that each of them matters.
      def without(id) = dup.tap { |copy| copy.instance_variable_set(:@policies, named(@policies.reject { it.id == id })) }

      # The Cedar response for one request. Cedar leaves out a rule that fails
      # while it is evaluated, and a forbid left out would let somebody
      # through, so any failure is raised.
      def decide(principal, action, resource, entities, context)
        uid = @actions[action] or raise UnknownAction, "no rule knows the action #{action.inspect}"
        request = CedarPolicy::Request.new(principal, uid, resource, context, schema: @schema)
        response = @authorizer.authorize(request, @policies, entities)
        errors = response.diagnostics.errors
        errors.empty? ? response : raise(Broken, errors.map(&:message).join("; "))
      rescue CedarPolicy::Error => e
        raise Broken, "#{action}: #{e.message}"
      end

      private

      # Each rule under the name it has in its @id, which is what a refusal or bin/policy quotes.
      def named(policies)
        policies.each_with_object(CedarPolicy::PolicySet.new) do |policy, set|
          id = policy.annotations["id"] or raise Broken, "a rule has no @id: #{policy}"
          set.add(policy.with_id(id))
        end
      end

      def check!
        found = CedarPolicy::Validator.new(@schema).validate(@policies)
        problems = found.errors.to_a + found.warnings.to_a
        raise Broken, problems.map(&:message).join("; ") if problems.any?
      end
    end
  end
end
