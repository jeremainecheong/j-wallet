# frozen_string_literal: true

require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for the locations pack.
    class LocationsService < Jwallet::Core::V1::LocationsService::Service
      include GrpcSupport

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def list_locations(request, _call)
        handle do
          rows = Locations.list(@db, merchant_id: request.merchant_id, closed: request.closed)
          V1::ListLocationsResponse.new(locations: rows.map { location(it) })
        end
      end

      def save_location(request, _call)
        handle do
          id = request.id.empty? ? nil : request.id
          location(Locations.save(@db, merchant_id: request.merchant_id, id:, name: request.name, address: request.address))
        end
      end

      def close_location(request, _call)
        handle { location(Locations.close(@db, merchant_id: request.merchant_id, id: request.id)) }
      end

      private

      def location(row) = V1::Location.new(**row.slice(:id, :name, :address), closed: !row[:archived_at].nil?)
    end
  end
end
