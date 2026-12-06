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
    end
  end
end
