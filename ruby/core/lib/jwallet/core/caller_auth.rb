# frozen_string_literal: true

require "digest"
require "grpc"
require "openssl"
require "jwallet/core_stub"
require_relative "caller_permissions"

module Jwallet
  module Core
    # Decides which service is calling and whether it may use this method, on
    # every call except health checks. Core moves money, so being able to
    # reach its port must not be enough: each caller sends its own token
    # (CORE_TOKEN_<CALLER>) and may use only what CallerPermissions lists.
    #
    # A refusal is PERMISSION_DENIED, not UNAUTHENTICATED: edge_api reports
    # UNAUTHENTICATED to merchants as "your API key is wrong", and a missing
    # service token is our mistake, not theirs.
    class CallerAuth < GRPC::ServerInterceptor
      MIN_TOKEN_LENGTH = 16
      # Where the rest of a call finds who is asking.
      CALLER = :jwallet_core_caller

      class NotConfigured < StandardError; end

      def self.from_env(env = ENV)
        tokens = CallerPermissions::CALLERS.to_h { |caller| [caller, CoreStub.tokens(caller, env:)] }
        new(tokens)
      end

      # tokens: {caller name => [token, ...]}
      def initialize(tokens)
        super()
        @callers = tokens.flat_map { |caller, list| list.map { |token| [digest(token), caller] } }
        if @callers.empty?
          raise NotConfigured,
                "set CORE_TOKEN_EDGE_API and CORE_TOKEN_ORCHESTRATOR; core takes no calls without them"
        end
        return unless tokens.values.flatten.any? { it.length < MIN_TOKEN_LENGTH }

        raise NotConfigured, "caller tokens need at least #{MIN_TOKEN_LENGTH} characters"
      end

      def request_response(call: nil, method: nil, **)
        Thread.current[CALLER] = authorize!(call, method)
        yield
      ensure
        Thread.current[CALLER] = nil
      end

      # Core has no streaming methods. One added later is refused until this
      # class is taught about it.
      def client_streamer(method: nil, **) = refuse(nil, method)
      def server_streamer(method: nil, **) = refuse(nil, method)
      def bidi_streamer(method: nil, **) = refuse(nil, method)

      private

      def authorize!(call, method)
        return if health?(method)

        caller = identify(call.metadata["authorization"].to_s.delete_prefix("Bearer "))
        refuse(caller, method) unless caller && CallerPermissions.allowed?(caller, method.receiver.class.service_name,
                                                                           method.name)
        caller
      end

      def health?(method) = method.receiver.is_a?(Grpc::Health::Checker)

      # Compares with every token, so timing says nothing about which matched.
      def identify(presented)
        presented = digest(presented)
        matches = @callers.select { |expected, _caller| OpenSSL.fixed_length_secure_compare(expected, presented) }
        matches.first&.last
      end

      def refuse(caller, method)
        warn "refused #{method&.name} from #{caller || 'an unknown caller'}"
        raise GRPC::PermissionDenied.new("this caller may not use this method", { "error-code" => "caller_refused" })
      end

      def digest(token) = Digest::SHA256.digest(token)
    end
  end
end
