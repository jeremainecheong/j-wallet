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
        path = request.path_info.split("/").reject(&:empty?)
        request.post? ? act(path, request, env) : tell(path, request)
      rescue JSON::ParserError
        json(400, { error: "the body must be JSON" })
      end

      private

      def tell(path, request)
        case path
        in ["healthz"] then json(200, { ok: true })
        in ["status"] then json(200, @engine.status.to_h)
        in ["website"] then json(200, @engine.for_sale("fern-and-field"))
        in ["bursts"] then bursts { |all| look(all, request) }
        in ["sales", id] then sale(id)
        in ["trips"] then trips { |all| trip(all, request.params["id"]) }
        in ["chases", id] then chase(id)
        else json(404, { error: "not found" })
        end
      end

      def act(path, request, env)
        case path
        in ["hooks", slug] then receive(slug)
        in ["reset"] then reset(env)
        in ["watch"] then watch(request)
        in ["bursts"] then bursts { |all| fire(all, body(request)) }
        in ["sales"] then sell(body(request))
        in ["trips"] then trips { |all| set_off(all, body(request)) }
        in ["chases"] then steal(body(request))
        in ["v1", "traces"] then report(request)
        in ["enter", role] if ROLES.include?(role) then enter(role)
        else json(404, { error: "not found" })
        end
      end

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
        asked = body(request)
        since = asked["since"]
        json(200, @engine.watch(role: asked["role"].to_s, since: since.is_a?(Integer) ? since : nil)
                         .merge(@engine.status.to_h, shared: @shared))
      end

      def body(request) = JSON.parse(request.body&.read.to_s.then { |raw| raw.empty? ? "{}" : raw })

      # There are none while the world is being built.
      def bursts
        all = @engine.bursts
        all ? yield(all) : json(409, { error: "building" })
      end

      # The order a visitor pays and then follows.
      def sell(asked)
        follow = @engine.follow or return json(409, @engine.status.to_h)

        case follow.start(visitor: Visitor.group(asked["visitor"].to_s))
        in Integer => wait then json(429, { error: "visitor", wait: })
        in Hash => sale then json(201, sale)
        end
      end

      def sale(id)
        found = @engine.follow&.look(id)
        found ? json(200, found) : json(404, { error: "not found" })
      end

      def trips
        all = @engine.trips
        all ? yield(all) : json(409, { error: "building" })
      end

      # A payment to send through every service: the web server pays it as Ines and passes the trace on.
      def set_off(all, asked)
        return json(400, { error: "no such way to pay" }) unless Trip::WAYS.include?(asked["way"])

        case all.start(way: asked["way"], visitor: Visitor.group(asked["visitor"].to_s))
        in [why, wait] then json(429, { error: why, wait: })
        in Trip => trip then json(201, trip.ticket)
        end
      end

      def trip(all, id)
        found = all.look(id:)
        found ? json(200, found.to_h) : json(404, { error: "not found" })
      end

      def steal(asked)
        all = @engine.chases or return json(409, { error: "building" })

        case all.start(visitor: Visitor.group(asked["visitor"].to_s))
        in [why, wait] then json(429, { error: why, wait: })
        in Chase => begun then json(201, { id: begun.id })
        end
      end

      def chase(id)
        found = @engine.chases&.look(id)
        found ? json(200, found.to_h) : json(404, { error: "not found" })
      end

      # What the services saw of it. While the world is being built there is nothing to keep, and that is no error.
      def report(request)
        @engine.trips&.report(request.body&.read.to_s, encoding: request.get_header("HTTP_CONTENT_ENCODING"))
        [200, { "content-type" => "application/x-protobuf" }, [""]]
      rescue ArgumentError, Google::Protobuf::ParseError, Zlib::Error
        json(400, { error: "not a trace" })
      end

      def look(all, request)
        seen = request.params
        json(200, all.look(id: seen["id"], answers: seen["answers"].to_i.clamp(0..), samples: seen["samples"].to_i.clamp(0..)))
      end

      def fire(all, asked)
        size, trouble = asked.values_at("size", "trouble")
        unless Burst::Plan::SIZES.include?(size) && Burst::Plan::TROUBLES.include?(trouble)
          return json(400, { error: "no such burst" })
        end

        case all.fire(size:, trouble:, visitor: Visitor.group(asked["visitor"].to_s))
        in Bursts::Refused(why: "busy", id:) then json(409, { error: "busy", id: })
        in Bursts::Refused(why:, wait:) then json(429, { error: why, wait: })
        in Burst => fired then json(202, { id: fired.id })
        end
      end

      # The shops' own servers. Northside's is unreliable, so its webhooks page has retries to show.
      def receive(slug)
        slug == "northside-books" && rand < 0.3 ? json(503, { error: "try again later" }) : json(200, { received: true })
      end

      def json(status, body) = [status, { "content-type" => "application/json" }, [JSON.generate(body)]]
    end
  end
end
