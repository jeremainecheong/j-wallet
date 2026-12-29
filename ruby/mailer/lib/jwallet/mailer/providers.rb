# frozen_string_literal: true

require_relative "providers/inbox"
require_relative "providers/resend"
require_relative "providers/smtp"

module Jwallet
  module Mailer
    # A provider delivers one Message. #deliver returns the provider's message
    # id, or raises one of:
    #
    #   Rejected   refused for good (a bad address): never tried again
    #   Deferred   refused for now, certainly not sent (rate limit, quota,
    #              wrong key, connection refused): tried again after retry_in
    #   any other  the outcome is unknown (a timeout after sending): tried
    #              again under the same key while the provider remembers it
    #
    # To add one, write a class with name, idempotency_window and deliver,
    # and list it here.
    module Providers
      class Rejected < StandardError; end

      class Deferred < StandardError
        attr_reader :retry_in

        def initialize(message, retry_in: nil)
          super(message)
          @retry_in = retry_in
        end
      end

      module_function

      def build(config, env: ENV)
        case config.provider
        when "inbox" then Inbox.new(Mailer.db)
        when "resend" then Resend.new(api_key: env.fetch("RESEND_API_KEY"), api_base: env.fetch("RESEND_API_BASE", Resend::API_BASE))
        when "smtp" then Smtp.new(env.fetch("SMTP_URL"))
        else raise ConfigurationError, "MAIL_PROVIDER must be inbox, resend or smtp, not #{config.provider}"
        end
      end
    end
  end
end
