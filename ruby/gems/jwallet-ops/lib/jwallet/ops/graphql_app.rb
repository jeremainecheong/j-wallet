# frozen_string_literal: true

require "rack"

module Jwallet
  module Ops
    # Rack endpoint for the ops schema. edge_api mounts it at /ops/graphql; it
    # also runs on its own with `bundle exec rackup` (see config.ru).
    #
    # Auth is a shared bearer token (OPS_API_TOKEN) held by the web server, so
    # the token never reaches a browser. With no token configured every request
    # is refused: the console fails closed.
    #
    # Without a db, it connects on the first authorised request, so a host app
    # (edge_api) boots and runs its own specs without OPS_DATABASE_URL.
    class GraphqlApp
      JSON_HEADERS = { "content-type" => "application/json", "cache-control" => "no-store" }.freeze

      def initialize(db: nil, token: nil, connect: -> { ReadDb.connect }, clock: -> { Time.now })
        @db = db
        @token = token
        @connect = connect
        @clock = clock
        @mutex = Mutex.new
      end

      def call(env)
        request = Rack::Request.new(env)
        return error(405, "use POST") unless request.post?
        return error(401, "unauthorized") unless authorized?(request)

        body = parse(request)
        return error(400, "body must be JSON with a query string") unless body

        result = Schema.execute(body["query"], variables: body["variables"] || {}, operation_name: body["operationName"],
                                               context: { queries: QuerySet.new { db }, now: @clock.call })
        [200, JSON_HEADERS.dup, [JSON.generate(result.to_h)]]
      end

      private

      def db = @db || @mutex.synchronize { @db ||= @connect.call }

      def authorized?(request)
        expected = (@token || ENV.fetch("OPS_API_TOKEN", nil)).to_s
        return false if expected.empty?

        presented = request.get_header("HTTP_AUTHORIZATION").to_s.delete_prefix("Bearer ")
        Rack::Utils.secure_compare(presented, expected)
      end

      def parse(request)
        body = JSON.parse(request.body.read)
        body if body.is_a?(Hash) && body["query"].is_a?(String)
      rescue JSON::ParserError
        nil
      end

      def error(status, message)
        [status, JSON_HEADERS.dup, [JSON.generate(errors: [{ message: }])]]
      end
    end
  end
end
