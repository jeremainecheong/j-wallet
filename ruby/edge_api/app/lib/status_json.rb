# frozen_string_literal: true

# The status page's messages as JSON (web/lib/status.ts reads it).
module StatusJson
  module_function

  def page(found)
    { stale: false, checked_at: time(found.checked_at_unix), components: found.components.map { component(it) },
      open: found.open.map { incident(it) }, past: found.past.map { incident(it) } }
  end

  # A day is [date, seconds fine, seconds slow, seconds down]: there are hundreds of them.
  def component(found)
    days = found.days.map { [it.day, it.operational_seconds, it.degraded_seconds, it.outage_seconds] }
    { name: found.name, level: found.level, since: time(found.since_unix), days: }
  end

  def incident(found)
    updates = found.updates.map { { id: it.id, stage: it.stage, body: it.body, at: time(it.created_at_unix) } }
    { id: found.id, kind: found.kind, title: found.title, level: found.level, stage: found.stage,
      components: found.components.to_a, automatic: found.automatic, starts_at: time(found.starts_at_unix),
      ends_at: time(found.ends_at_unix),
      resolved_at: time(found.resolved_at_unix), updates: }
  end

  def time(unix) = unix.zero? ? nil : Time.at(unix).utc.iso8601
end
