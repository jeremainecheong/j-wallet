# frozen_string_literal: true

require "json"
require "logger"
require "time"

module Jwallet
  module Telemetry
    # One JSON object per line on stdout. Log a String, or a Hash for fields
    # you will want to search by:
    #
    #   logger.info(event: "webhook.delivered", event_id:, attempt:)
    #
    # Inside a request the line carries trace_id and span_id, so Grafana can
    # jump from a log line to its trace and back.
    module Logs
      def self.logger(io = $stdout, level: ENV.fetch("LOG_LEVEL", "INFO"))
        io.sync = true if io.respond_to?(:sync=)
        Logger.new(io, level:, formatter: Formatter.new)
      end

      class Formatter < Logger::Formatter
        BACKTRACE_LINES = 12

        def call(severity, time, progname, message)
          Metrics::LOG_EVENTS.increment(labels: { level: severity.downcase }) if %w[ERROR FATAL].include?(severity)
          line = { time: time.utc.iso8601(3), level: severity.downcase, service: Telemetry.service || progname }
          line.merge!(trace_fields)
          line.merge!(message_fields(message))
          "#{JSON.generate(line)}\n"
        rescue StandardError => e
          # A line that cannot be formatted must not raise into a payment.
          "#{JSON.generate(level: 'error', message: "unloggable #{message.class}: #{e.class}")}\n"
        end

        private

        def trace_fields
          context = OpenTelemetry::Trace.current_span.context
          context.valid? ? { trace_id: context.hex_trace_id, span_id: context.hex_span_id } : {}
        end

        def message_fields(message)
          case message
          when Hash then Redactor.value(message)
          when Exception then exception_fields(message)
          else { message: Redactor.text(message.is_a?(String) ? message.strip : message.inspect) }
          end
        end

        def exception_fields(error)
          { message: Redactor.text("#{error.class}: #{error.message}"), error: error.class.name,
            backtrace: error.backtrace&.first(BACKTRACE_LINES) }.compact
        end
      end
    end
  end
end
