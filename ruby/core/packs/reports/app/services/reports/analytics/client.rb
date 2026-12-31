# frozen_string_literal: true

require "json"
require "net/http"

module Reports
  module Analytics
    # Talks to ClickHouse over HTTP, with connections that stay open.
    #
    #   CLICKHOUSE_URL   http://user:password@host:8123
    class Client
      # It said no, or said nothing: a report is then made without it.
      class Failed < StandardError; end

      OPEN_SECONDS = 1
      # Amounts as numbers, times as we write them, and the answer in one piece, so that a query that
      # fails halfway is an error and not a short answer.
      SETTINGS = { output_format_json_quote_64bit_integers: 0, date_time_input_format: "best_effort",
                   wait_end_of_query: 1 }.freeze
      NETWORK = [SystemCallError, SocketError, IOError, Timeout::Error, Net::ProtocolError, Net::HTTPBadResponse].freeze

      def self.from_env
        url = ENV["CLICKHOUSE_URL"].to_s
        new(url) unless url.empty?
      end

      # seconds: how long a query may take, on the server as well as here.
      def initialize(url, seconds: 60)
        @uri = URI(url)
        @seconds = seconds
        @idle = Queue.new
      end

      def with(seconds:) = self.class.new(@uri.to_s, seconds:)

      # The rows of a SELECT as hashes with symbol keys. params fill {name:Type} in the SQL.
      def rows(sql, params = {}, **settings)
        body = run("#{sql}\nFORMAT JSONEachRow", params, **settings)
        body.each_line.map { JSON.parse(it, symbolize_names: true) }
      end

      # lines: rows as JSON, one a line.
      def insert(table, lines) = run("INSERT INTO #{table} FORMAT JSONEachRow\n#{lines}")

      def run(sql, params = {}, **settings)
        found = post(query(params, settings), sql)
        body = found.body.to_s.force_encoding(Encoding::UTF_8)
        raise Failed, body[0, 500] unless found.is_a?(Net::HTTPSuccess) && !found.key?("X-ClickHouse-Exception-Code")

        body
      end

      private

      def query(params, settings)
        given = params.to_h { |name, value| ["param_#{name}", escaped(value)] }
        "/?#{URI.encode_www_form(**SETTINGS, max_execution_time: @seconds, **settings, **given.transform_keys(&:to_sym))}"
      end

      # Parameters are read as ClickHouse's tab separated text.
      def escaped(value) = value.to_s.gsub(/[\\\t\n\r]/, "\\" => "\\\\", "\t" => "\\t", "\n" => "\\n", "\r" => "\\r")

      def post(path, body)
        request = Net::HTTP::Post.new(path, "Content-Type" => "text/plain; charset=UTF-8")
        request.basic_auth(*[@uri.user, @uri.password].map { URI.decode_uri_component(it.to_s) }) if @uri.user
        request.body = body
        connection = idle || connect
        found = connection.request(request)
        @idle << connection
        found
      rescue *NETWORK => e
        connection&.finish if connection&.started?
        raise Failed, "#{e.class}: #{e.message}"
      end

      def idle
        @idle.pop(true)
      rescue ThreadError
        nil
      end

      # Net::HTTP opens a connection again that was closed while it was idle, and only sends again what
      # may be sent twice. Everything here may, but a POST is not known to be.
      def connect
        Net::HTTP.new(@uri.host, @uri.port, nil).tap do |http|
          http.open_timeout = OPEN_SECONDS
          http.read_timeout = http.write_timeout = @seconds + 1
          http.keep_alive_timeout = 5
          http.start
        end
      end
    end
  end
end
