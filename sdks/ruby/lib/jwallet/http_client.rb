# frozen_string_literal: true

require "erb"
require "json"
require "net/http"
require "openssl"
require "securerandom"
require "uri"

module JWallet
  # Requests and retries. Standard library only, and safe to share between
  # threads: each request opens its own connection.
  class HttpClient
    MAX_DELAY = 8.0
    LOST = [SystemCallError, SocketError, IOError, Timeout::Error, OpenSSL::SSL::SSLError, Net::ProtocolError,
            Net::HTTPBadResponse].freeze

    # Ids go into the path, so an empty one would silently call another endpoint.
    def self.segment(id)
      raise ArgumentError, "an id is required" if id.to_s.empty?

      ERB::Util.url_encode(id.to_s)
    end

    def initialize(api_key:, base_url:, api_version:, max_retries:, timeout:)
      @api_key = api_key || ENV.fetch("JWALLET_API_KEY", nil)
      raise Error, "no API key: pass api_key or set JWALLET_API_KEY" if @api_key.to_s.empty?

      @base_url = (base_url || ENV.fetch("JWALLET_BASE_URL", "http://localhost:3001")).chomp("/")
      @api_version = api_version
      @max_retries = max_retries
      @timeout = timeout
    end

    def get(path, query = {})
      query = query.compact
      request(Net::HTTP::Get, query.empty? ? path : "#{path}?#{URI.encode_www_form(query)}")
    end

    def post(path, body = {}, idempotency_key: nil)
      request(Net::HTTP::Post, path, body: JSON.generate(body.compact), idempotency_key: idempotency_key || SecureRandom.uuid)
    end

    private

    def request(verb, path, body: nil, idempotency_key: nil)
      uri = URI(@base_url + path)
      (0..).each do |attempt|
        last = attempt >= @max_retries
        response = exchange(uri, verb, body, idempotency_key, last)
        if response
          answer = parse(response.body)
          return Resource.new(answer) if response.is_a?(Net::HTTPSuccess) && answer

          refuse!(response, answer, last)
        end
        sleep(delay(attempt, response && response["retry-after"]))
      end
    end

    # The response, or nil when none came and another attempt is due.
    def exchange(uri, verb, body, idempotency_key, last)
      message = verb.new(uri, headers(body, idempotency_key))
      message.body = body if body
      Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: @timeout, read_timeout: @timeout,
                                          write_timeout: @timeout, max_retries: 0) { |http| http.request(message) }
    rescue *LOST => e
      raise ConnectionError.new("no answer from J-Wallet at #{@base_url}: #{e.message}", idempotency_key) if last

      nil
    end

    # Raises unless the refusal is worth another attempt.
    def refuse!(response, answer, last)
      error = answer && answer["error"].is_a?(Hash) ? answer["error"] : {}
      status = response.code.to_i
      retryable = status == 429 || status >= 500 || (status == 409 && error["code"] == "contention")
      raise APIError.build(status, error, response["x-request-id"]) if last || !retryable
    end

    def headers(body, idempotency_key)
      { "Accept" => "application/json", "Authorization" => "Bearer #{@api_key}", "JWallet-Version" => @api_version,
        "User-Agent" => "jwallet-ruby/#{VERSION}", "Content-Type" => ("application/json" if body),
        "Idempotency-Key" => idempotency_key }.compact
    end

    # Half a second, doubling, with jitter; Retry-After when the server asks
    # for longer.
    def delay(attempt, retry_after)
      backoff = [0.5 * (2**attempt), MAX_DELAY].min * rand(0.5..1.0)
      retry_after.to_f.clamp(backoff, MAX_DELAY)
    end

    def parse(body)
      value = JSON.parse(body.to_s)
      value if value.is_a?(Hash)
    rescue JSON::ParserError
      nil
    end
  end
end
