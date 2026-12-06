# frozen_string_literal: true

require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for buyer accounts (packs/identity).
    class BuyersService < Jwallet::Core::V1::BuyersService::Service
      include GrpcSupport

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def start_sign_in(request, _call)
        sign_in_errors do
          result = BuyerAccounts.start_sign_in(@db, email: request.email)
          V1::StartSignInResponse.new(sign_in_id: result.fetch("sign_in_id"), code: result.fetch("code"),
                                      existing_account: result.fetch("existing_account"),
                                      expires_at_unix: result.fetch("expires_at").to_i)
        end
      end

      def verify_sign_in(request, _call)
        sign_in_errors do
          result = BuyerAccounts.verify_sign_in(@db, sign_in_id: request.sign_in_id, code: request.code)
          V1::VerifySignInResponse.new(account: account(result.fetch("account")), created: result.fetch("created"))
        end
      end

      def get_buyer_account(request, _call)
        sign_in_errors { V1::GetBuyerAccountResponse.new(account: account(BuyerAccounts.find!(@db, request.buyer_id))) }
      end

      private

      # Buyer account errors, then the shared mapping.
      def sign_in_errors(&)
        handle(&)
      rescue BuyerAccounts::CodeInvalid => e
        fail_with GRPC::Unauthenticated, e.message, "code_invalid"
      rescue BuyerAccounts::CodeExpired => e
        fail_with GRPC::Unauthenticated, e.message, "code_expired"
      rescue BuyerAccounts::NotFound => e
        fail_with GRPC::NotFound, e.message, "resource_missing"
      rescue BuyerAccounts::InvalidRequest => e
        fail_with GRPC::InvalidArgument, e.message, "parameter_invalid"
      rescue BuyerAccounts::TooManyCodes => e
        fail_with GRPC::ResourceExhausted, e.message, "too_many_codes"
      end

      def account(hash)
        V1::BuyerAccount.new(buyer_id: hash.fetch("buyer_id"), email: hash.fetch("email"),
                             created_at_unix: hash.fetch("created_at").to_i)
      end
    end
  end
end
