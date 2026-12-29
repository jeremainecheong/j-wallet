# frozen_string_literal: true

require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for the onboarding pack.
    class MerchantsService < Jwallet::Core::V1::MerchantsService::Service
      include GrpcSupport

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def create_merchant(request, _call)
        handle do
          result = Merchants.create(@db, **idempotency(request), name: request.name, fee_bps: request.fee_bps)
          V1::CreateMerchantResponse.new(merchant_id: result.fetch("merchant_id"))
        end
      end

      def create_api_key(request, _call)
        handle do
          ::Billing.require_within_limit!(@db, ::Billing.account_id_for(@db, request.merchant_id), "api_keys",
                                          Merchants.api_key_count(@db, request.merchant_id))
          result = Merchants.create_api_key(@db, merchant_id: request.merchant_id)
          V1::CreateApiKeyResponse.new(api_key_id: result.fetch("api_key_id"), secret: result.fetch("secret"))
        end
      end

      def authenticate_api_key(request, _call)
        handle do
          result = Merchants.authenticate(@db, secret: request.secret)
          V1::AuthenticateApiKeyResponse.new(merchant_id: result.fetch("merchant_id"), api_key_id: result.fetch("api_key_id"),
                                             mode: result.fetch("mode"), expires_at_unix: result["expires_at"].to_i)
        end
      end

      def revoke_api_key(request, _call)
        handle do
          Merchants.revoke_api_key(@db, merchant_id: request.merchant_id, api_key_id: request.api_key_id)
          V1::RevokeApiKeyResponse.new
        end
      end
    end
  end
end
