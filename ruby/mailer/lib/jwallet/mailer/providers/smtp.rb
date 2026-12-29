# frozen_string_literal: true

require "uri"

module Jwallet
  module Mailer
    module Providers
      # Any SMTP server: Amazon SES, or Mailpit on a laptop.
      #   SMTP_URL=smtp://user:password@host:587   STARTTLS when offered
      #   SMTP_URL=smtps://user:password@host:465  TLS from the start
      #
      # SMTP has no idempotency keys. A connection lost after the message was
      # handed over could mean a second copy, so an unknown outcome is not
      # retried (window 0).
      class Smtp
        UNSENT = [Errno::ECONNREFUSED, Errno::EHOSTUNREACH, SocketError].freeze

        def initialize(url)
          require "mail"
          uri = URI(url)
          raise ConfigurationError, "SMTP_URL must start with smtp:// or smtps://" unless %w[smtp smtps].include?(uri.scheme)

          tls = uri.scheme == "smtps"
          @settings = { address: uri.host, port: uri.port || (tls ? 465 : 587), tls:, enable_starttls_auto: !tls,
                        user_name: uri.user && URI.decode_uri_component(uri.user),
                        password: uri.password && URI.decode_uri_component(uri.password),
                        authentication: uri.user && :plain, open_timeout: 5, read_timeout: 15 }.compact
        end

        def name = "smtp"
        def external? = true
        def idempotency_window = 0

        def deliver(message)
          mail = build(message)
          mail.delivery_method(:smtp, **@settings)
          mail.deliver!
          mail.message_id
        rescue Net::SMTPFatalError, Net::SMTPSyntaxError => e
          raise Rejected, e.message
        rescue Net::SMTPServerBusy, Net::SMTPAuthenticationError, Net::OpenTimeout, *UNSENT => e
          raise Deferred, "#{e.class}: #{e.message}"
        end

        def build(message)
          ::Mail.new(charset: "UTF-8").tap do |mail|
            mail.from = message.from
            mail.to = message.to
            mail.reply_to = message.reply_to if message.reply_to
            mail.subject = message.subject
            message.headers.each { |name, value| mail[name] = value }
            mail.message_id = "<#{message.id}@#{mail.from_addrs.first.split('@').last}>"
            mail.text_part = ::Mail::Part.new { body(message.text) }.tap { it.content_type = "text/plain; charset=UTF-8" }
            mail.html_part = ::Mail::Part.new { body(message.html) }.tap { it.content_type = "text/html; charset=UTF-8" }
          end
        end
      end
    end
  end
end
