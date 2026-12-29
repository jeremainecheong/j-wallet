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
          location(id ? save(request, id:) : open_location(request))
        end
      end

      def close_location(request, _call)
        handle { location(Locations.close(@db, merchant_id: request.merchant_id, id: request.id)) }
      end

      private

      def save(request, **)
        Locations.save(@db, merchant_id: request.merchant_id, name: request.name, address: request.address, **)
      end

      # A place to sell from comes with a till to sell on. If adding that fails, the shop can still add one.
      def open_location(request)
        save(request).tap do |row|
          Till::Registers.save(@db, merchant_id: request.merchant_id, name: "Till 1", location_id: row[:id])
        end
      end

      def location(row) = V1::Location.new(**row.slice(:id, :name, :address), closed: !row[:archived_at].nil?)
    end
  end
end
