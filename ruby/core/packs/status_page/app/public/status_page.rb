# frozen_string_literal: true

# What the public status page says. The orchestrator's schedule calls check
# every minute; a part of jwallet is shown as in trouble after two bad checks in
# a row and as fine again after five good ones, and an incident is opened and
# closed with it. Once a person writes in an incident, only people change it.
#
# When this code cannot run there is no check, so the page's "last checked"
# grows old and the page says so instead of staying green.
module StatusPage
  COMPONENTS = %w[payments wallets topups payouts dashboard developers emails].freeze
  LEVELS = %w[OPERATIONAL DEGRADED OUTAGE].freeze
  ACTING_ROLES = %w[OPERATOR ADMIN].freeze
  MAX_DAYS = 90
  MAX_TITLE = 120
  MAX_BODY = 2_000

  STATES = Sequel[:status][:components]
  DAYS = Sequel[:status][:component_days]
  INCIDENTS = Sequel[:status][:incidents]
  UPDATES = Sequel[:status][:incident_updates]

  class InvalidRequest < StandardError; end
  class NotFound < StandardError; end
  # The operator's role may not do this.
  class NotAllowed < StandardError; end
  # The incident is already over.
  class Closed < StandardError; end

  module_function

  # {components:, open:, past:, checked_at:}, see Reader.
  def read(db, days: MAX_DAYS) = Reader.new(db).call(days.to_i.clamp(1, MAX_DAYS))

  # probes: {"edge_api" => true}; alerts: [{name:, severity:, service:}].
  # Returns the names of the parts that did not look right.
  def check(db, probes:, alerts: [])
    readings = Readings.new(db).call(probes:, alerts:)
    Record.new(db).call(readings)
    readings.reject { |_, reading| reading.level == "OPERATIONAL" }.keys
  end

  # Opens an incident or plans maintenance, once per id. Returns its id.
  def open(db, token:, id:, ip: nil, **)
    Desk.new(db, staff!(db, token), ip).open(id:, **)
  end

  # Adds an update, once per id, and closes the incident when stage is final.
  def update(db, token:, id:, incident_id:, stage:, body:, ip: nil)
    Desk.new(db, staff!(db, token), ip).update(id:, incident_id:, stage:, body:)
  end

  def find!(db, id) = Reader.new(db).incident!(id)

  def staff!(db, token)
    operator = Operators.authenticate(db, token:)
    raise NotAllowed, "your role can look but not write here" unless ACTING_ROLES.include?(operator["role"])

    operator
  end
  private_class_method :staff!
end
