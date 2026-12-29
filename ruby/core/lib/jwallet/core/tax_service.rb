# frozen_string_literal: true

require_relative "grpc_support"
require_relative "tax_proto"

module Jwallet
  module Core
    # gRPC transport for the tax pack.
    class TaxService < Jwallet::Core::V1::TaxService::Service
      include GrpcSupport
      include TaxProto

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def get_tax_settings(request, _call)
        handle { settings(request) }
      end

      def update_tax_settings(request, _call)
        handle do
          default_rate_id = request.default_rate_id.empty? ? nil : request.default_rate_id
          tax_settings(::Tax.update(@db, merchant_id: request.merchant_id, default_rate_id:, inclusive: request.inclusive,
                                         number: request.number))
        end
      end

      def save_tax_rate(request, _call)
        handle do
          id = request.id.empty? ? nil : request.id
          ::Tax.save_rate(@db, merchant_id: request.merchant_id, id:, name: request.name, percent_ppm: request.percent_ppm)
          settings(request)
        end
      end

      def archive_tax_rate(request, _call)
        handle do
          ::Tax.archive_rate(@db, merchant_id: request.merchant_id, id: request.id)
          settings(request)
        end
      end

      private

      def settings(request) = tax_settings(::Tax.settings(@db, merchant_id: request.merchant_id))
    end
  end
end
