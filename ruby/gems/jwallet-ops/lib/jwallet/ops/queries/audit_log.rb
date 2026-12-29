# frozen_string_literal: true

module Jwallet
  module Ops
    module Queries
      # Security events (audit.events), newest first.
      class AuditLog
        MAX_LIMIT = 500

        # Recorded each time an operator opens a page, so it outnumbers the rest.
        PAGE_VIEW = "console.viewed"

        def initialize(db)
          @db = db
        end

        def list(action: nil, actor_id: nil, page_views: true, limit: 100)
          ds = @db[Sequel[:audit][:events]].select(:id, :occurred_at, :actor_type, :actor_id, :action, :target, :ip, :details)
          ds = ds.where(action:) if action
          ds = ds.exclude(action: PAGE_VIEW) unless page_views || action
          ds = ds.where(actor_id:) if actor_id
          ds.reverse(:occurred_at).limit(limit.clamp(1, MAX_LIMIT)).all
        end
      end
    end
  end
end
