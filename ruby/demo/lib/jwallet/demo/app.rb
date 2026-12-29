# frozen_string_literal: true

require "json"
require "rack"

module Jwallet
  module Demo
    # The control API, for the web server only: its port is never published.
    # Everything that changes something is a POST. In a shared demo only this
    # machine may start over (bin/start-over), never a visitor.
    class App
      ROLES = %w[buyer merchant operator].freeze

      def initialize(engine, shared: Demo.shared?)
        @engine = engine
        @shared = shared
      end

      def call(env)
        request = Rack::Request.new(env)
        case [request.request_method, *request.path_info.split("/").reject(&:empty?)]
        in ["GET", "healthz"] then json(200, { ok: true })
        in ["GET", "status"] then json(200, @engine.status.to_h)
        in ["GET", "website"] then json(200, @engine.for_sale("fern-and-field"))
        in ["POST", "hooks", slug] then receive(slug)
        in ["POST", "reset"] then reset(env)
        in ["POST", "watch"] then watch(request)
        in ["POST", "enter", role] if ROLES.include?(role) then enter(role)
        else json(404, { error: "not found" })
        end
      rescue JSON::ParserError
        json(400, { error: "the body must be JSON" })
      end

      private

      def reset(env)
        return json(403, { error: "a shared demo starts over by itself" }) if @shared && !loopback?(env)

        json(@engine.reset ? 202 : 409, @engine.status.to_h)
      end

      # The connection's own address; headers can claim anything.
      def loopback?(env) = %w[127.0.0.1 ::1].include?(env["REMOTE_ADDR"])

      def enter(role)
        return json(409, @engine.status.to_h) unless @engine.status.state == "ready"

        json(200, @engine.door.public_send(role))
      end

      def watch(request)
        body = JSON.parse(request.body&.read.to_s.then { |raw| raw.empty? ? "{}" : raw })
        since = body["since"]
        json(200, @engine.watch(role: body["role"].to_s, since: since.is_a?(Integer) ? since : nil)
                         .merge(@engine.status.to_h, shared: @shared))
      end

      # The shops' own servers. Northside's is unreliable, so its webhooks page has retries to show.
      def receive(slug)
        slug == "northside-books" && rand < 0.3 ? json(503, { error: "try again later" }) : json(200, { received: true })
      end

      def json(status, body) = [status, { "content-type" => "application/json" }, [JSON.generate(body)]]
    end
  end
end
