# frozen_string_literal: true

module Jwallet
  module Mailer
    module Push
      # Which kinds an owner wants on their devices: integration.push_preferences.
      module Choices
        TABLE = Sequel[:integration][:push_preferences]

        module_function

        # [{category:, title:, description:, enabled:}], in display order.
        def list(db, owner)
          categories = Push.categories(Push.audience!(owner))
          off = db[TABLE].where(owner:, enabled: false).select_map(:category)
          categories.map { { category: it.name, title: it.title, description: it.description, enabled: !off.include?(it.name) } }
        end

        def set(db, owner, category, enabled)
          kinds = Push.categories(Push.audience!(owner)).map(&:name)
          raise InvalidRequest, "no such kind of notification" unless kinds.include?(category)

          db[TABLE].insert_conflict(target: %i[owner category], update: { enabled:, updated_at: Sequel::CURRENT_TIMESTAMP })
                   .insert(owner:, category:, enabled:)
          list(db, owner)
        end
      end
    end
  end
end
