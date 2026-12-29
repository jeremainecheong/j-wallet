# frozen_string_literal: true

require "jwallet/telemetry"

module Jwallet
  module Telemetry
    # Rack middleware: one span, one metric and one log line per request. The
    # line has no query string, no parameters and no IP address.
    #
    # An app can describe a request better than its path and status do:
    #   env[Rack::OPERATION] = "approveOrder"   (GraphQL field; from code only)
    #   env[Rack::OUTCOME]   = "error"          (a failure served as HTTP 200)
    #   env[Rack::IDS]       = { "order_id" => ... }
    class Rack
      OPERATION = "jwallet.operation"
      OUTCOME = "jwallet.outcome"
      IDS = "jwallet.ids"
      METHODS = %w[GET POST PUT PATCH DELETE HEAD OPTIONS].freeze

      # routes: { "/path" => label } for apps without a Rails router.
      # quiet: paths that only monitoring calls.
      def initialize(app, routes: {}, quiet: %w[/up /healthz /readyz])
        @app = app
        @routes = routes
        @quiet = quiet
      end

      def call(env)
        return @app.call(env) if @quiet.include?(env["PATH_INFO"])

        started = Metrics.now
        parent = Tracing.parent_from("traceparent" => env["HTTP_TRACEPARENT"], "tracestate" => env["HTTP_TRACESTATE"])
        Tracing.in_span(env["REQUEST_METHOD"].to_s, kind: :server, parent:) do |span|
          status, headers, body = respond(env, started)
          describe(span, env, status, started)
          [status, headers, body]
        end
      end

      private

      def respond(env, started)
        @app.call(env)
      rescue StandardError
        observe(env, 500, started)
        raise
      end

      def describe(span, env, status, started)
        observe(env, status, started) => { route:, outcome:, method: }
        return unless span.recording?

        span.name = "#{method} #{route}"
        span.add_attributes({ "http.request.method" => method, "http.route" => route, "http.response.status_code" => status }
                            .merge(Tracing.ids(env[IDS] || {})))
        span.status = OpenTelemetry::Trace::Status.error("HTTP #{status}") if outcome == "error"
      end

      def observe(env, status, started)
        method = METHODS.include?(env["REQUEST_METHOD"]) ? env["REQUEST_METHOD"] : "OTHER"
        seen = { method:, route: route(env), outcome: env[OUTCOME] || outcome(status) }
        seconds = Metrics.now - started
        Metrics::HTTP.observe(seconds, labels: seen)
        Telemetry.logger.info({ event: "http.request", **seen, status:, duration_ms: (seconds * 1000).round(1),
                                request_id: env["action_dispatch.request_id"], **(env[IDS] || {}) }.compact)
        seen
      end

      # A route template, never the raw path: "/v1/orders/:id".
      def route(env)
        pattern = rails_route(env) || @routes[env["PATH_INFO"]]
        return "unmatched" unless pattern

        env[OPERATION] ? "#{pattern} #{env[OPERATION]}" : pattern
      end

      # Rails keeps the matched route and writes it out only when asked.
      def rails_route(env)
        return unless defined?(ActionDispatch::Request)

        ActionDispatch::Request.new(env).route_uri_pattern&.delete_suffix("(.:format)")
      end

      def outcome(status)
        if status >= 500 then "error"
        elsif status >= 400 then "rejected"
        else "ok"
        end
      end
    end
  end
end
