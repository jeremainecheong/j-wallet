# frozen_string_literal: true

require "rack"

module Jwallet
  module Ops
    # Rack endpoint for the ops schema. edge_api mounts it at /ops/graphql.
    #
    # Two checks, and it fails closed on both. The bearer token
    # (OPS_API_TOKEN) proves the caller is the web server; it never reaches a
    # browser. The X-Ops-Session header proves which operator is asking:
    # authenticate turns it into an operator, or nil, and records what they
    # looked at. Without an authenticate callable no one gets in.
    #
    # Without a db, it connects on the first authorised request, so a host app
    # (edge_api) boots and runs its own specs without OPS_DATABASE_URL.
    class GraphqlApp
      JSON_HEADERS = { "content-type" => "application/json", "cache-control" => "no-store" }.freeze

      # Fields that say nothing about customers or money, so asking for them
      # is not recorded.
      UNRECORDED = %w[operator __typename __schema __type].freeze

      # authenticate: ->(token:, operation:, target:, ip:) { Operator or nil }
      def initialize(db: nil, token: nil, authenticate: nil, connect: -> { ReadDb.connect }, clock: -> { Time.now })
        @db = db
        @token = token
        @authenticate = authenticate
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

        operator = operator_for(request, body)
        return error(401, "sign in to continue", code: "OPERATOR_SESSION") unless operator

        result = Schema.execute(body["query"], variables: body["variables"] || {}, operation_name: body["operationName"],
                                               context: { queries: QuerySet.new { db }, now: @clock.call, operator: })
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

      def operator_for(request, body)
        session = request.get_header("HTTP_X_OPS_SESSION").to_s
        return if @authenticate.nil? || session.empty?

        variables = body["variables"].is_a?(Hash) ? body["variables"] : {}
        @authenticate.call(token: session, operation: viewed_fields(body), target: (variables["query"] || variables["id"]).to_s,
                           ip: request.get_header("HTTP_X_CLIENT_IP").to_s)
      end

      # Top-level fields the query asks for, for the audit log. Taken from the
      # query itself, not from the name its author gave it.
      def viewed_fields(body)
        operations = GraphQL.parse(body["query"]).definitions.grep(GraphQL::Language::Nodes::OperationDefinition)
        names = operations.flat_map(&:selections).map { it.respond_to?(:name) ? it.name.to_s : "fragment" }
        (names.uniq - UNRECORDED).join(",")
      rescue GraphQL::ParseError
        "" # Schema.execute reports the syntax error and reads nothing
      end

      def parse(request)
        body = JSON.parse(request.body.read)
        body if body.is_a?(Hash) && body["query"].is_a?(String)
      rescue JSON::ParserError
        nil
      end

      def error(status, message, code: nil)
        body = { errors: [{ message:, extensions: code && { code: } }.compact] }
        [status, JSON_HEADERS.dup, [JSON.generate(body)]]
      end
    end
  end
end
