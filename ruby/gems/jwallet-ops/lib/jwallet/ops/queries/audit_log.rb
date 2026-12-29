# frozen_string_literal: true

module Jwallet
  module Ops
    module Queries
      # Security events (audit.events), newest first.
      class AuditLog
        MAX_LIMIT = 500

        # Recorded each time an operator looks at something, so they outnumber the rest.
        VIEWS = %w[console.viewed customer.searched customer.opened].freeze

        def initialize(db)
          @db = db
        end

        def list(action: nil, actor_id: nil, page_views: true, limit: 100)
          ds = @db[Sequel[:audit][:events]].select(:id, :occurred_at, :actor_type, :actor_id, :action, :target, :ip, :details)
          ds = ds.where(action:) if action
          ds = ds.exclude(action: VIEWS) unless page_views || action
          ds = ds.where(actor_id:) if actor_id
          with_names(ds.reverse(:occurred_at).limit(limit.clamp(1, MAX_LIMIT)).all)
        end

        private

        def with_names(events)
          return events if events.none? { it[:actor_type] == "operator" }

          names = @db[Sequel[:audit][:staff_names]].select_hash(:id, :name)
          events.map { it.merge(actor_name: names[it[:actor_id]]) }
        end
      end
    end
  end
end
