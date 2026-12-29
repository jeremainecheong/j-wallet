# frozen_string_literal: true

require "json"
require "net/http"
require "uri"

module Jwallet
  module Demo
    # Talks to the offline Stripe fake, sending the same requests the Stripe
    # bridge sends. While a Timeline moment is set, the fake runs the request
    # at that moment, so both sides of the books agree on dates.
    class FakeStripe
      class Error < StandardError; end

      def initialize(url: ENV.fetch("STRIPE_API_BASE", "http://127.0.0.1:12111"),
                     api_key: ENV.fetch("STRIPE_SECRET_KEY", "sk_test_jwallet_fake"))
        @uri = URI(url)
        @api_key = api_key
      end

      def get(path, params = {}, account: nil)
        query = params.empty? ? "" : "?#{form(params)}"
        call(Net::HTTP::Get.new("/v1/#{path}#{query}"), account:)
      end

      def post(path, params = {}, key: nil, account: nil, declined_ok: false)
        request = Net::HTTP::Post.new("/v1/#{path}")
        request.body = form(params)
        request["Content-Type"] = "application/x-www-form-urlencoded"
        request["Idempotency-Key"] = key if key
        call(request, account:, declined_ok:)
      end

      # A test control under /_fake.
      def control(path, body = nil, method: body.nil? ? "GET" : "POST")
        request = Net::HTTP.const_get(method.capitalize).new("/_fake/#{path}")
        request.body = JSON.generate(body) if body
        call(request)
      end

      # Every object of a list, newest first.
      def all(path, params = {}, account: nil)
        items = []
        loop do
          page = get(path, params.merge(limit: 100, starting_after: items.last&.fetch("id")).compact, account:)
          items.concat(page.fetch("data"))
          return items unless page["has_more"]
        end
      end

      private

      def call(request, account: nil, declined_ok: false)
        request["Authorization"] = "Bearer #{@api_key}"
        request["Stripe-Account"] = account if account
        request["Stripe-Fake-Now"] = Timeline.moment.to_i.to_s if Timeline.moment
        response = connection.request(request)
        body = JSON.parse(response.body)
        return body if response.is_a?(Net::HTTPSuccess)
        # A declined PaymentIntent comes back inside the error, as from Stripe.
        return body.dig("error", "payment_intent") if declined_ok && body.dig("error", "payment_intent")

        raise Error, "#{request.method} #{request.path}: #{response.code} #{body.dig('error', 'message')}"
      rescue IOError, SystemCallError, Timeout::Error => e
        Thread.current[:jwallet_demo_http] = nil
        raise Error, "the Stripe fake did not answer: #{e.class}"
      end

      def connection
        Thread.current[:jwallet_demo_http] ||=
          Net::HTTP.new(@uri.host, @uri.port, nil).tap { |http| http.keep_alive_timeout = 30 }.start
      end

      # Stripe's form encoding: a[b]=1, list[0]=x.
      def form(params) = URI.encode_www_form(flatten(params))

      def flatten(value, prefix = nil)
        case value
        when Hash then value.flat_map { |k, v| flatten(v, prefix ? "#{prefix}[#{k}]" : k.to_s) }
        when Array then value.each_with_index.flat_map { |v, i| flatten(v, "#{prefix}[#{i}]") }
        when nil then []
        else [[prefix, value.to_s]]
        end
      end
    end
  end
end
