# frozen_string_literal: true

# What edge_api asks Redis, as spans of the request that asked: limits, keys, sessions (config/initializers/telemetry.rb
# subscribes). Their names say what was done and
# never to which key, because a key can hold somebody's address.
module CacheSpans
  HIT = "jwallet.cache_hit"

  module_function

  def record(name, started, finished, _id, payload)
    return unless OpenTelemetry::Trace.current_span.recording?

    now = Time.now
    asked = "redis #{name[/\Acache_(\w+)/, 1]}"
    span = Jwallet::Telemetry.tracer.start_span(asked, kind: :client, start_timestamp: now - (finished - started),
                                                       attributes: { "db.system.name" => "redis" })
    span.set_attribute(HIT, payload[:hit]) if [true, false].include?(payload[:hit])
    span.finish(end_timestamp: now)
  end
end
