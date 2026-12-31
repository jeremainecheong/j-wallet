# frozen_string_literal: true

require "json"

module Accounts
  # The organisation's history: who did what, and when.
  module Audit
    TABLE = Sequel[:accounts][:audit_events]
    MAX_PAGE = 100

    module_function

    # In the same transaction as the change it describes.
    def record!(db, organisation_id:, user_id:, action:, target: "", detail: {})
      Jwallet::Shared::Db.require_transaction!(db)
      db[TABLE].insert(organisation_id:, actor_user_id: user_id, action:, target: target.to_s[0, 200],
                       detail: Sequel.cast(JSON.generate(detail), :jsonb))
    end

    # For actions that another service carried out, such as a refund made
    # from the dashboard. The user must belong to the organisation.
    def record(db, user_id:, organisation_id:, action:, target:, detail:)
      raise InvalidRequest, "action is required" unless action.to_s.match?(/\A[a-z_]+\.[a-z_]+\z/)

      Jwallet::Shared::Db.transaction(db) do
        Access.role!(db, user_id:, organisation_id:)
        record!(db, organisation_id:, user_id:, action:, target:, detail:)
      end
      nil
    end

    # Newest first. before is the id of the last event already seen.
    # Returns [events, has_more].
    def list(db, user_id:, organisation_id:, limit: 50, before: nil)
      limit = 50 if limit.to_i.zero?
      raise InvalidRequest, "limit must be between 1 and #{MAX_PAGE}" unless limit.between?(1, MAX_PAGE)

      rows = Jwallet::Shared::Db.transaction(db) do
        Access.require!(db, "team.see_history", user_id:, organisation_id:)
        page(db, organisation_id, before).limit(limit + 1).all
      end
      [rows.first(limit).map { view(it) }, rows.length > limit]
    end

    def page(db, organisation_id, before)
      scope = db[TABLE].join(USERS, id: :actor_user_id).where(organisation_id:)
                       .select_all(:audit_events).select_append(:email, :name)
                       .reverse(Sequel[:audit_events][:created_at], Sequel[:audit_events][:id])
      return scope if before.to_s.empty?

      cursor = db[TABLE].where(id: before, organisation_id:).first if Jwallet::Shared::Ids.uuid?(before)
      raise InvalidRequest, "before must be one of this organisation's events" unless cursor

      scope.where(Sequel.lit("(audit_events.created_at, audit_events.id) < (?, ?)", cursor[:created_at], cursor[:id]))
    end

    def view(row)
      { "id" => row[:id], "action" => row[:action], "target" => row[:target], "detail_json" => row[:detail].to_s,
        "actor_email" => row[:email], "actor_name" => row[:name], "created_at" => row[:created_at] }
    end

    private_class_method :page, :view
  end
end
