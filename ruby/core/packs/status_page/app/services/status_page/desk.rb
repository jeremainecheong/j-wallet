# frozen_string_literal: true

module StatusPage
  # What staff write. Every write goes to the audit log.
  class Desk
    STAGES = { "INCIDENT" => %w[INVESTIGATING IDENTIFIED MONITORING RESOLVED],
               "MAINTENANCE" => %w[SCHEDULED COMPLETED] }.freeze
    FINAL = %w[RESOLVED COMPLETED].freeze
    LONGEST_MAINTENANCE = 7 * 86_400

    def initialize(db, operator, ip)
      @db = db
      @operator = operator
      @ip = ip
    end

    def open(id:, kind:, title:, level:, components:, body:, starts_at: nil, ends_at: nil)
      raise InvalidRequest, "kind must be INCIDENT or MAINTENANCE" unless STAGES.key?(kind)

      uuid!(id)
      row = { id:, kind:, title: text(title, MAX_TITLE, "title"), level: level!(level), components: parts!(components),
              stage: STAGES[kind].first, created_by: operator_id, **times(kind, starts_at, ends_at) }
      body = text(body, MAX_BODY, "message")
      Jwallet::Shared::Db.transaction(@db) do
        next if @db[INCIDENTS].insert_conflict.returning(:id).insert(row).empty?

        say(SecureRandom.uuid, id, row[:stage], body)
        audit("status.#{kind.downcase}_opened", id)
      end
      id
    end

    def update(id:, incident_id:, stage:, body:)
      uuid!(id)
      body = text(body, MAX_BODY, "message")
      Jwallet::Shared::Db.transaction(@db) do
        incident = Jwallet::Shared::Ids.uuid?(incident_id) && @db[INCIDENTS].where(id: incident_id).for_update.first
        raise NotFound, "incident #{incident_id} not found" unless incident
        next unless @db[UPDATES].where(id:).empty?
        raise Closed, "this is already over" if incident[:resolved_at]
        raise InvalidRequest, "stage does not fit" unless STAGES.fetch(incident[:kind]).include?(stage)

        # From here on the checks leave it to people.
        @db[INCIDENTS].where(id: incident_id).update(stage:, automatic: false,
                                                     resolved_at: FINAL.include?(stage) ? Sequel::CURRENT_TIMESTAMP : nil)
        say(id, incident_id, stage, body)
        audit("status.updated", incident_id, stage:)
      end
      incident_id
    end

    private

    def operator_id = @operator.fetch("operator_id")

    def times(kind, starts_at, ends_at)
      return {} if kind == "INCIDENT"
      raise InvalidRequest, "say when the work starts and ends" unless starts_at && ends_at
      raise InvalidRequest, "the end must come after the start" unless ends_at > starts_at
      raise InvalidRequest, "the end must be in the future" unless ends_at > Time.now
      raise InvalidRequest, "planned work can last a week at most" if ends_at - starts_at > LONGEST_MAINTENANCE

      { starts_at:, ends_at: }
    end

    def level!(level)
      LEVELS.include?(level) ? level : raise(InvalidRequest, "level must be one of #{LEVELS.join(', ')}")
    end

    def parts!(components)
      chosen = components.uniq
      raise InvalidRequest, "choose at least one part of jwallet" if chosen.empty?
      raise InvalidRequest, "unknown part of jwallet" unless (chosen - COMPONENTS).empty?

      Sequel.lit("?::STRING[]", "{#{chosen.join(',')}}")
    end

    def uuid!(id)
      raise InvalidRequest, "id must be a UUID" unless Jwallet::Shared::Ids.uuid?(id)
    end

    def text(value, max, name)
      value = value.to_s.strip
      raise InvalidRequest, "#{name} is required" if value.empty?
      raise InvalidRequest, "#{name} must be at most #{max} characters" if value.length > max

      value
    end

    def say(id, incident_id, stage, body) = @db[UPDATES].insert(id:, incident_id:, stage:, body:, operator_id:)

    def audit(action, incident_id, **details)
      Audit.record(@db, action:, actor_type: "operator", actor_id: operator_id, target: "incident:#{incident_id}", ip: @ip,
                        details: { actor_name: @operator["name"], **details })
    end
  end
end
