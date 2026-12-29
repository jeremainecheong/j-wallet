# frozen_string_literal: true

require "json"
require "net/http"

module Jwallet
  module Mailer
    module Providers
      # Resend's HTTP API (https://resend.com/docs/api-reference). Resend
      # remembers an Idempotency-Key for 24 hours; the email id is the key.
      class Resend
        API_BASE = "https://api.resend.com"
        UNSENT = [Errno::ECONNREFUSED, Errno::EHOSTUNREACH, Net::OpenTimeout, SocketError, OpenSSL::SSL::SSLError].freeze

        def initialize(api_key:, api_base: API_BASE, clock: -> { Time.now })
          @api_key = api_key
          @uri = URI("#{api_base}/emails")
          @clock = clock
        end

        def name = "resend"
        def external? = true
        def idempotency_window = 23 * 60 * 60

        def deliver(message)
          response = post(message)
          body = parse(response.body)
          return body.fetch("id") if response.is_a?(Net::HTTPSuccess)

          refuse(response, body)
        rescue *UNSENT => e
          raise Deferred, "#{e.class}: #{e.message}"
        end

        private

        def post(message)
          request = Net::HTTP::Post.new(@uri)
          request["Authorization"] = "Bearer #{@api_key}"
          request["Content-Type"] = "application/json"
          request["Idempotency-Key"] = message.id
          request["User-Agent"] = "jwallet-mailer/1.0"
          request.body = JSON.generate({ from: message.from, to: [message.to], subject: message.subject, html: message.html,
                                         text: message.text, reply_to: message.reply_to,
                                         headers: message.headers.empty? ? nil : message.headers }.compact)
          Net::HTTP.start(@uri.host, @uri.port, use_ssl: @uri.scheme == "https", open_timeout: 5, read_timeout: 15) do |http|
            http.request(request)
          end
        end

        def refuse(response, body)
          code = body["name"].to_s
          detail = "#{response.code} #{code}: #{body['message']}"
          case response.code.to_i
          # The key was used with another body: we changed a template between
          # two attempts, and the first one did go out.
          when 409 then code == "invalid_idempotent_request" ? "already-accepted" : raise(detail)
          when 429 then raise Deferred.new(detail, retry_in: wait(response, code))
          # Our key or domain, not this email: keep it until that is fixed.
          when 401, 403 then raise Deferred, detail
          when 400..499 then raise Rejected, detail
          else raise detail
          end
        end

        def wait(response, code)
          return seconds_to_midnight if code.end_with?("quota_exceeded")

          Float(response["retry-after"], exception: false) || 1.0
        end

        # Quotas reset at midnight UTC.
        def seconds_to_midnight
          now = @clock.call.utc
          86_400 - ((now.hour * 3600) + (now.min * 60) + now.sec) + 60
        end

        def parse(body)
          parsed = JSON.parse(body.to_s)
          parsed.is_a?(Hash) ? parsed : {}
        rescue JSON::ParserError
          {}
        end
      end
    end
  end
end
