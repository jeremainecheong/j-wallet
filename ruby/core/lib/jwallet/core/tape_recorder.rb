# frozen_string_literal: true

require "grpc"
require "grpc/health/checker"
require "jwallet/telemetry"
require_relative "caller_auth"
require_relative "request_origin"
require_relative "tape"

module Jwallet
  module Core
    # Puts what core is asked and what it answers on the tape while somebody
    # reads it. Otherwise it costs one comparison. A mistake in here is logged
    # and the caller never hears of it.
    class TapeRecorder < GRPC::ServerInterceptor
      ANSWER = :jwallet_tape_answer
      NOT_KEPT = [Grpc::Health::Checker, Jwallet::Core::V1::TapeService::Service].map(&:service_name).freeze
      UNKNOWN = GRPC::Core::StatusCodes::UNKNOWN

      # gRPC gives interceptors the request and not the answer, so it is noted here on its way out.
      module Answers
        def server_unary_response(message, **)
          Thread.current[ANSWER] = message if Thread.current[ANSWER] == :awaited
          super
        end
      end
      GRPC::ActiveCall.prepend(Answers)

      def initialize(tape)
        super()
        @tape = tape
      end

      def request_response(request: nil, call: nil, method: nil, **, &)
        return yield if !@tape.recording? || NOT_KEPT.include?(method.receiver.class.service_name)

        listen(request, call, method, &)
      end

      private

      def listen(request, call, method)
        started = nanos
        Thread.current[ANSWER] = :awaited
        yield.tap { keep(request, call, method, started, response: Thread.current[ANSWER]) }
      rescue GRPC::BadStatus => e
        keep(request, call, method, started, refusal: refusal(e.code, e.metadata.to_h["error-code"], e.details))
        raise
      rescue StandardError => e
        keep(request, call, method, started, refusal: refusal(UNKNOWN, nil, e.class.name))
        raise
      ensure
        Thread.current[ANSWER] = nil
      end

      def keep(request, call, method, started, response: nil, refusal: nil)
        origin = RequestOrigin::HEADERS.transform_values { call.metadata[it].to_s[0, RequestOrigin::MAX_LENGTH] }
        @tape.add(Tape::Entry.new(service: method.receiver.class.service_name, rpc: rpc_name(method),
                                  caller: Thread.current[CallerAuth::CALLER].to_s, request: request.class.encode(request),
                                  response: response ? response.class.encode(response) : "", refusal:,
                                  started_at_unix_nanos: started, ended_at_unix_nanos: nanos,
                                  risk_address: origin[:address], risk_device: origin[:device]))
      rescue StandardError => e
        Telemetry.logger.error(event: "tape.failed", rpc: method&.name, error: e.class.name, message: e.message)
      end

      def refusal(code, error_code, message)
        Jwallet::Core::V1::TapeRefusal.new(code:, error_code: error_code.to_s, message: message.to_s.scrub)
      end

      # :pay_with_wallet to "PayWithWallet", as the service spells it.
      def rpc_name(method)
        names = (@names ||= {})[method.receiver.class.service_name] ||=
          method.receiver.class.rpc_descs.keys.to_h { [GRPC::GenericService.underscore(it.to_s).to_sym, it.to_s] }
        names.fetch(method.name)
      end

      def nanos = Process.clock_gettime(Process::CLOCK_REALTIME, :nanosecond)
    end
  end
end
