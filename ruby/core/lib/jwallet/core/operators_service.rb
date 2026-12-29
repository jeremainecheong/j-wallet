# frozen_string_literal: true

require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for ops console sessions (packs/operators).
    class OperatorsService < Jwallet::Core::V1::OperatorsService::Service
      include GrpcSupport

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def sign_in_operator(request, _call)
        handle do
          session = Operators.sign_in(@db, email: request.email, password: request.password, code: request.code, ip: request.ip)
          V1::SignInOperatorResponse.new(token: session.fetch("token"), expires_at_unix: session.fetch("expires_at").to_i,
                                         operator: operator(session.fetch("operator")))
        rescue Operators::SignInRefused => e
          fail_with GRPC::Unauthenticated, e.message, "sign_in_refused"
        end
      end

      def authenticate_operator(request, _call)
        handle do
          found = Operators.authenticate(@db, token: request.token, operation: request.operation, target: request.target,
                                              ip: request.ip)
          V1::AuthenticateOperatorResponse.new(operator: operator(found))
        rescue Operators::Unauthenticated => e
          fail_with GRPC::Unauthenticated, e.message, "session_ended"
        end
      end

      def sign_out_operator(request, _call)
        handle do
          Operators.sign_out(@db, token: request.token, ip: request.ip)
          V1::SignOutOperatorResponse.new
        end
      end

      private

      def operator(hash) = V1::Operator.new(**hash.transform_keys(&:to_sym))
    end
  end
end
