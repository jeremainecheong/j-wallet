# frozen_string_literal: true

require "delegate"
require "opentelemetry/sdk"
require "opentelemetry/exporter/otlp"

module Jwallet
  module Telemetry
    # Spans, sent in batches to OTEL_EXPORTER_OTLP_ENDPOINT. Without an
    # endpoint the OpenTelemetry API stays in its no-op form.
    module Tracing
      PROPAGATOR = OpenTelemetry::Trace::Propagation::TraceContext::TextMapPropagator.new
      # Business ids that may go on a span. They are what an operator has in
      # hand ("order X is stuck"), and they identify no person.
      ID_FIELDS = %i[order_id attempt_id payment_id refund_id payout_id dispute_id merchant_id funding_plan_id topup_id
                     payment_intent_id stripe_event_id stripe_refund_id].freeze

      # Fields that hold a message whose own id has another name.
      NESTED = { order: :order_id, refund: :refund_id, payout: :payout_id, dispute: :dispute_id, plan: :funding_plan_id,
                 topup: :topup_id, attempt: nil, card_attempt: nil }.freeze

      # Losing spans is not a failure of the service, so the exporter's errors
      # are warnings here and do not count towards the error alert.
      class ExporterLog < SimpleDelegator
        def error(...) = warn(...)
      end

      class << self
        def enabled? = !ENV.fetch("OTEL_EXPORTER_OTLP_ENDPOINT", "").empty?

        def setup(service)
          return unless enabled?

          OpenTelemetry.logger = ExporterLog.new(Telemetry.logger)
          OpenTelemetry::SDK.configure do |config|
            config.service_name = service
            # Trace context only. Baggage would forward whatever a caller put in it.
            config.propagators = [PROPAGATOR]
          end
          at_exit { OpenTelemetry.tracer_provider.shutdown(timeout: 3) }
        end

        # Runs the block in a span. An exception marks the span as failed with
        # its class and a redacted message, and is raised on. refusal says
        # which exceptions are an ordinary "no" (not found, declined): those
        # must not turn a healthy trace red.
        def in_span(name, kind: :internal, attributes: nil, parent: nil, links: nil, refusal: nil, started_at: nil)
          span = Telemetry.tracer.start_span(name, kind:, attributes:, with_parent: parent, links:, start_timestamp: started_at)
          OpenTelemetry::Trace.with_span(span) { yield span }
        rescue StandardError => e
          fail_span(span, e) if span && !refusal&.call(e)
          raise
        ensure
          span&.finish
        end

        def fail_span(span, error)
          span.set_attribute("error.type", error.class.name.to_s)
          span.status = OpenTelemetry::Trace::Status.error(Redactor.text("#{error.class}: #{error.message}")[0, 512])
        end

        # The current span as a W3C traceparent, to store next to a message;
        # nil outside a sampled trace.
        def traceparent
          context = OpenTelemetry::Trace.current_span.context
          return unless context.valid? && context.trace_flags.sampled?

          "00-#{context.hex_trace_id}-#{context.hex_span_id}-01"
        end

        # The parent context for work that began in another process.
        def parent_from(carrier)
          PROPAGATOR.extract(carrier, context: OpenTelemetry::Context.empty)
        end

        # {"jwallet.order_id" => ...} from a protobuf message or a Hash, looking
        # one level into the message a response wraps (response.order.id).
        def ids(source)
          found = own_ids(source)
          NESTED.each do |field, id_field|
            next unless (inner = read(source, field))

            found["jwallet.#{id_field}"] = read(inner, :id) if id_field
            found.merge!(own_ids(inner))
          end
          found.delete_if { |_, id| !id.is_a?(String) || id.empty? }
        end

        private

        def own_ids(source) = ID_FIELDS.to_h { |field| ["jwallet.#{field}", read(source, field)] }.compact

        def read(source, field)
          return source[field.to_s] || source[field] if source.is_a?(Hash)

          source.public_send(field) if source.respond_to?(field)
        end
      end
    end
  end
end
