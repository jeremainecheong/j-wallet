# frozen_string_literal: true

require "net/http"
require "timeout"

module Jwallet
  module WebhookDispatcher
    # POSTs one webhook and reports what happened. Never raises for network or
    # HTTP failures: those are outcomes to record, not exceptions. Redirects
    # are not followed (a 3xx counts as a failure), so a merchant cannot
    # bounce a delivery to an address UrlGuard would have refused.
    class HttpSender
      Result = Data.define(:status, :body, :error, :duration_ms) do
        def success? = !status.nil? && status.between?(200, 299)
      end

      USER_AGENT = "JWallet-Webhooks/1.0"
      MAX_BODY = 1024
      # For the whole exchange. The timeouts below only bound each wait, so an
      # answer sent one byte at a time could hold a worker for hours.
      MAX_SECONDS = 20

      def initialize(allow_private_hosts: false, allow_http: false, open_timeout: 5, read_timeout: 10,
                     max_seconds: MAX_SECONDS,
                     resolver: UrlGuard.method(:addresses))
        @allow_private_hosts = allow_private_hosts
        @allow_http = allow_http
        @open_timeout = open_timeout
        @read_timeout = read_timeout
        @max_seconds = max_seconds
        @resolver = resolver
      end

      def post(url, body, headers)
        started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        uri = UrlGuard.parse!(url, allow_http: @allow_http)
        ip = UrlGuard.resolve!(uri, allow_private: @allow_private_hosts, resolver: @resolver)
        status, answer = Timeout.timeout(@max_seconds, Timeout::Error, "no complete answer in #{@max_seconds}s") do
          request(uri, ip, body, headers)
        end
        Result.new(status:, body: answer, error: nil, duration_ms: elapsed_ms(started))
      rescue UrlGuard::Rejected, StandardError => e
        Result.new(status: nil, body: nil, error: "#{e.class}: #{e.message}"[0, MAX_BODY], duration_ms: elapsed_ms(started))
      end

      private

      def request(uri, ip, body, headers)
        http = Net::HTTP.new(uri.host, uri.port)
        http.ipaddr = ip
        http.use_ssl = uri.scheme == "https"
        http.open_timeout = @open_timeout
        http.read_timeout = @read_timeout
        http.write_timeout = @read_timeout
        req = Net::HTTP::Post.new(uri.request_uri)
        req["Content-Type"] = "application/json"
        req["User-Agent"] = USER_AGENT
        req["Accept-Encoding"] = "identity"
        headers.each { |k, v| req[k] = v }
        req.body = body
        http.start { |h| exchange(h, req) }
      end

      # The status and the start of the answer. The rest is never read, however
      # much there is: leaving closes the connection.
      def exchange(http, req)
        http.request(req) do |response|
          answer = +""
          response.read_body do |chunk|
            answer << chunk
            return [response.code.to_i, truncate(answer)] if answer.bytesize >= MAX_BODY
          end
          return [response.code.to_i, truncate(answer)]
        end
      end

      def truncate(text)
        text.byteslice(0, MAX_BODY).scrub
      end

      def elapsed_ms(started) = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round
    end
  end
end
