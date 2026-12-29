# frozen_string_literal: true

module StatusPage
  # Everything the public page shows, in four small queries.
  class Reader
    Component = Data.define(:name, :level, :since, :days)
    Day = Data.define(:day, :operational_secs, :degraded_secs, :outage_secs)
    Incident = Data.define(:id, :kind, :title, :level, :stage, :components, :automatic, :starts_at, :ends_at, :resolved_at,
                           :updates)
    Update = Data.define(:id, :stage, :body, :created_at)

    # STRING[] arrives as "{a,b}" unless something loaded Sequel's pg_array;
    # names of parts need no quoting.
    def self.array(value) = value.is_a?(String) ? value.delete("{}\"").split(",") : value.to_a

    def initialize(db) = @db = db

    def call(days)
      states = @db[STATES].as_hash(:name)
      history = days_since(days).all.group_by { it[:component] }
      open = incidents(@db[INCIDENTS].where(resolved_at: nil).order(:starts_at, :id))
      past = incidents(over_since(days).reverse(:starts_at, :id).limit(100))
      { components: COMPONENTS.map { component(it, states[it], history[it].to_a, open) }, open:, past:,
        checked_at: states.values.map { it[:checked_at] }.max }
    end

    def incident!(id)
      found = Jwallet::Shared::Ids.uuid?(id) && incidents(@db[INCIDENTS].where(id:)).first
      found or raise NotFound, "incident #{id} not found"
    end

    private

    def days_since(days) = @db[DAYS].where(Sequel.lit("day > (now() AT TIME ZONE 'UTC')::DATE - ?::INT8", days)).order(:day)

    def over_since(days)
      @db[INCIDENTS].exclude(resolved_at: nil).where(Sequel.lit("starts_at > now() - ?::INTERVAL", "#{days} days"))
    end

    def component(name, state, history, open)
      level = state ? state[:level] : "OPERATIONAL"
      level = said(name, open) || level
      days = history.map { |row| Day.new(**row.slice(*Day.members)) }
      Component.new(name:, level:, since: state && state[:since], days:)
    end

    # People know better than the checks: what they wrote about a part wins
    # when it is worse, and planned work is called that.
    def said(name, open)
      now = Time.now
      mine = open.select { !it.automatic && it.components.include?(name) && it.starts_at <= now }
      return "MAINTENANCE" if mine.any? { it.kind == "MAINTENANCE" }

      mine.map(&:level).reject { it == "OPERATIONAL" }.max_by { LEVELS.index(it) }
    end

    def incidents(scope)
      rows = scope.all
      updates = @db[UPDATES].where(incident_id: rows.map { it[:id] }).reverse(:created_at, :id).all.group_by { it[:incident_id] }
      rows.map do |row|
        said = updates[row[:id]].to_a.map { Update.new(**it.slice(*Update.members)) }
        Incident.new(**row.slice(*Incident.members), components: self.class.array(row[:components]), updates: said)
      end
    end
  end
end
