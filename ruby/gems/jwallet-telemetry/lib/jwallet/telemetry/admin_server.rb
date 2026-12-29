# frozen_string_literal: true

require "json"
require "socket"

module Jwallet
  module Telemetry
    # A tiny HTTP server for Prometheus and Kubernetes probes, on its own port
    # so that it is never reachable through the public one:
    #
    #   GET /metrics   Prometheus text format
    #   GET /healthz   200 while the process is not stuck (liveness)
    #   GET /readyz    200 while its dependencies answer too (readiness)
    #
    # One thread and one request at a time is enough for a scrape every few
    # seconds, and keeps every worker free of a web server.
    module AdminServer
      READ_TIMEOUT = 2
      REASONS = { 200 => "OK", 404 => "Not Found", 405 => "Method Not Allowed", 503 => "Service Unavailable" }.freeze

      class << self
        attr_reader :port

        def start(port, host: ENV.fetch("METRICS_HOST", "0.0.0.0"))
          return @port if @thread&.alive?

          server = TCPServer.new(host, port)
          @port = server.addr[1]
          @thread = Thread.new { loop { serve(server) } }
          @thread.name = "telemetry-admin"
          @port
        rescue Errno::EADDRINUSE
          # Another worker of the same forked server has it and, with
          # METRICS_DIR, answers for all of them.
          Telemetry.logger.info(event: "telemetry.port_taken", port:)
          nil
        end

        def respond(method, path)
          return [405, "text/plain", ""] unless method == "GET"

          case path
          when "/metrics" then [200, Prometheus::Client::Formats::Text::CONTENT_TYPE, Metrics.render]
          when "/healthz" then health(Health.live)
          when "/readyz" then health(Health.ready)
          else [404, "text/plain", ""]
          end
        end

        private

        def serve(server)
          client = server.accept
          client.timeout = READ_TIMEOUT
          method, target = client.gets("\n", 1024).to_s.split
          nil while (line = client.gets("\n", 8192)) && !line.strip.empty?
          write(client, *respond(method, target.to_s.split("?").first))
        rescue IOError, SystemCallError
          nil # the scraper went away or stalled
        ensure
          client&.close
        end

        def write(client, status, type, body)
          client.write("HTTP/1.1 #{status} #{REASONS.fetch(status)}\r\ncontent-type: #{type}\r\n" \
                       "content-length: #{body.bytesize}\r\nconnection: close\r\n\r\n#{body}")
        end

        def health(results)
          ok = Health.ok?(results)
          [ok ? 200 : 503, "application/json", JSON.generate(status: ok ? "ok" : "failing", checks: results)]
        end
      end
    end
  end
end
