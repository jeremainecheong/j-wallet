# frozen_string_literal: true

require "json"

# Rack middleware that turns requests away while too many are waiting for a
# thread. Without it a burst beyond what the server can do makes everybody wait,
# then wait longer: at twice our capacity the queue reached 20 seconds, and went
# on making new arrivals wait after the burst had ended. With it the wait stays
# near a second, and the rest are told at once to try again.
#
# Puma hands out the oldest request first, so the ones turned away are those
# that have already waited longest. Nothing has happened to them yet, so
# repeating them is safe.
class Overload
  MESSAGE = "jwallet is busy right now. Nothing has happened yet; try again in a moment."
  # Health checks: a busy server is not a broken one, and must not be restarted.
  ALWAYS_SERVED = "/up"

  # Requests queued behind the one this thread is serving. Nil outside Puma.
  QUEUE = -> { Thread.current.puma_server&.backlog if Thread.current.respond_to?(:puma_server) }

  def initialize(app, max_waiting:, waiting: QUEUE)
    @app = app
    @max_waiting = max_waiting
    @waiting = waiting
  end

  def call(env)
    return @app.call(env) if @waiting.call.to_i <= @max_waiting || env["PATH_INFO"] == ALWAYS_SERVED

    body = env["PATH_INFO"] == "/graphql" ? graphql_error : rest_error
    [503, { "content-type" => "application/json; charset=utf-8", "retry-after" => "1" }, [JSON.generate(body)]]
  end

  private

  def rest_error
    ErrorEnvelope.body(type: "api_error", code: "service_unavailable", message: MESSAGE, request_id: nil)
  end

  def graphql_error
    { errors: [{ message: MESSAGE, extensions: { code: "RETRY" } }] }
  end
end
