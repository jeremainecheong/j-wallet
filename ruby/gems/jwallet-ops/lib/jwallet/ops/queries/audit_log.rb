# frozen_string_literal: true

module Jwallet
  module Ops
    module Queries
      # Security events (audit.events), newest first.
      class AuditLog
        MAX_LIMIT = 500

        def initialize(db)
          @db = db
        end

        def list(action: nil, actor_id: nil, limit: 100)
          ds = @db[Sequel[:audit][:events]].select(:id, :occurred_at, :actor_type, :actor_id, :action, :target, :ip, :details)
          ds = ds.where(action:) if action
          ds = ds.where(actor_id:) if actor_id
          ds.reverse(:occurred_at).limit(limit.clamp(1, MAX_LIMIT)).all
        end
      end
    end
  end
end
