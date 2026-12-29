# frozen_string_literal: true

module StatusPage
  # Writes one round of readings: time spent at each level, where each part
  # stands, and the incident that goes with it.
  class Record
    # A gap longer than this was not measured, and is not counted as anything.
    LONGEST_GAP = 180
    BAD_CHECKS = 2
    GOOD_CHECKS = 5
    COLUMNS = { "OPERATIONAL" => :operational_secs, "DEGRADED" => :degraded_secs, "OUTAGE" => :outage_secs }.freeze

    def initialize(db)
      @db = db
      @incident = AutomaticIncident.new(db)
    end

    def call(readings)
      Jwallet::Shared::Db.transaction(@db) do
        @db[STATES].insert_conflict.multi_insert(COMPONENTS.map { { name: it } })
        states = @db[STATES].select_append(seconds_since(:checked_at).as(:gap)).order(:name).for_update.as_hash(:name)
        levels = readings.to_h { |name, reading| [name, advance(states.fetch(name), reading)] }
        @incident.end_planned_work
        @incident.follow(levels)
      end
    end

    private

    # Returns the level the page shows from now on.
    def advance(state, reading)
      count_time(state, reading.level)
      streak = state[:reading] == reading.level ? state[:streak] + 1 : 1
      level = settled?(reading.level, streak) ? reading.level : state[:level]
      changes = { reading: reading.level, streak:, causes: Sequel.lit("?::STRING[]", literal_array(reading.causes)),
                  checked_at: Sequel::CURRENT_TIMESTAMP }
      moved = level == state[:level] ? {} : { level:, since: Sequel::CURRENT_TIMESTAMP }
      @db[STATES].where(name: state[:name]).update(**changes, **moved)
      level
    end

    def settled?(level, streak) = streak >= (level == "OPERATIONAL" ? GOOD_CHECKS : BAD_CHECKS)

    def count_time(state, level)
      seconds = state[:gap].to_i
      return unless seconds.between?(1, LONGEST_GAP)

      column = COLUMNS.fetch(level)
      @db[DAYS].insert_conflict(target: %i[component day], update: { column => Sequel[:component_days][column] + seconds })
               .insert(component: state[:name], day: Sequel.lit("(now() AT TIME ZONE 'UTC')::DATE"), column => seconds)
    end

    def seconds_since(column) = Sequel.lit("extract(epoch FROM now() - ?)::INT8", column)
    def literal_array(texts) = "{#{texts.map { |t| "\"#{t.gsub(/["\\]/, '')}\"" }.join(',')}}"
  end
end
