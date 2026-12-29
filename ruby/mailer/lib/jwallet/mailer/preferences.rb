# frozen_string_literal: true

module Jwallet
  module Mailer
    # Which optional emails an owner ("buyer:<id>" or "merchant:<id>") wants.
    module Preferences
      TABLE = Sequel[:integration][:email_preferences]

      class InvalidRequest < StandardError; end

      module_function

      # [{category:, title:, description:, enabled:}], in display order.
      def list(db, owner)
        categories = Categories.optional_for(audience!(owner))
        off = db[TABLE].where(owner:, enabled: false).select_map(:category)
        categories.map { |c| { category: c.name, title: c.title, description: c.description, enabled: !off.include?(c.name) } }
      end

      def set(db, owner, category, enabled)
        unless Categories.optional_for(audience!(owner)).any? { it.name == category }
          raise InvalidRequest, "#{category} emails cannot be turned off"
        end

        now = Sequel::CURRENT_TIMESTAMP
        db[TABLE].insert_conflict(target: %i[owner category], update: { enabled:, updated_at: now })
                 .insert(owner:, category:, enabled:)
        list(db, owner)
      end

      def wants?(db, owner, category)
        return true unless owner && category.optional?

        db[TABLE].where(owner:, category: category.name, enabled: false).empty?
      end

      def audience!(owner)
        kind, id = owner.to_s.split(":", 2)
        return kind if %w[buyer merchant].include?(kind) && Jwallet::Shared::Ids.uuid?(id)

        raise InvalidRequest, "owner must be buyer:<id> or merchant:<id>"
      end
      private_class_method :audience!
    end
  end
end
