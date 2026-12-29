# frozen_string_literal: true

require "grpc"
require "jwallet/telemetry"

module Jwallet
  module Telemetry
    module Grpc
      CODES = GRPC::Core::StatusCodes.constants.to_h { |name| [GRPC::Core::StatusCodes.const_get(name), name.to_s] }.freeze
      # Our fault or our infrastructure's, as opposed to a refused request.
      ERRORS = %w[UNKNOWN DEADLINE_EXCEEDED RESOURCE_EXHAUSTED UNIMPLEMENTED INTERNAL UNAVAILABLE DATA_LOSS].freeze

      # Outermost server interceptor: a span (joined to the caller's trace)
      # and a metric per call, and a log line when it failed.
      class ServerInterceptor < GRPC::ServerInterceptor
        def request_response(request: nil, call: nil, method: nil, **)
          rpc = "#{method.owner.name.to_s.split('::').last}/#{method.name}"
          started = Metrics.now
          code = "OK"
          Tracing.in_span("core #{rpc}", kind: :server, refusal: Grpc.method(:refusal?),
                                             parent: Tracing.parent_from(call&.metadata || {})) do |span|
            span.add_attributes(Tracing.ids(request).merge("rpc.system" => "grpc", "rpc.method" => rpc)) if span.recording?
            yield.tap { |response| span.add_attributes(Tracing.ids(response)) if span.recording? }
          rescue StandardError => e
            code = Grpc.code(e)
            failed(span, rpc, code, e)
            raise
          end
        ensure
          Metrics::GRPC_SERVER.observe(Metrics.now - started, labels: { rpc:, code: }) if started
        end

        private

        def failed(span, rpc, code, error)
          reason = error.metadata["error-code"] if error.is_a?(GRPC::BadStatus) && error.metadata.is_a?(Hash)
          span.add_attributes({ "rpc.grpc.status" => code, "jwallet.error_code" => reason }.compact)
          return unless ERRORS.include?(code)

          line = { event: "grpc.error", rpc:, code:, error_code: reason, error: error.class.name, message: error.message }
          line[:backtrace] = error.backtrace&.first(12) unless error.is_a?(GRPC::BadStatus)
          Telemetry.logger.error(line.compact)
        end
      end

      # Prepended to every client stub: times the call and passes the trace on
      # in the traceparent header.
      module ClientStub
        def request_response(method, req, marshal, unmarshal, metadata: {}, **)
          rpc = method.delete_prefix("/").sub(%r{\A.*\.(\w+/)}, '\1')
          started = Metrics.now
          code = "OK"
          Tracing.in_span("call #{rpc}", kind: :client, refusal: Grpc.method(:refusal?)) do
            header = Tracing.traceparent
            super(method, req, marshal, unmarshal, metadata: header ? metadata.merge("traceparent" => header) : metadata, **)
          end
        rescue GRPC::BadStatus => e
          code = Grpc.code(e)
          raise
        ensure
          Metrics::GRPC_CLIENT.observe(Metrics.now - started, labels: { rpc:, code: })
        end
      end

      def self.code(error) = error.is_a?(GRPC::BadStatus) ? CODES.fetch(error.code, "UNKNOWN") : "UNKNOWN"

      # Not found, not enough money: an answer, not a failure.
      def self.refusal?(error) = error.is_a?(GRPC::BadStatus) && !ERRORS.include?(code(error))

      def self.instrument_clients! = GRPC::ClientStub.prepend(ClientStub)
    end
  end
end
