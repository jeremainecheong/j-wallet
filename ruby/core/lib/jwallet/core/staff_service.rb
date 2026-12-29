# frozen_string_literal: true

require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for the staff pack.
    class StaffService < Jwallet::Core::V1::StaffService::Service
      include GrpcSupport

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def list_staff(request, _call)
        handle { V1::ListStaffResponse.new(staff: Staff.list(@db, merchant_id: request.merchant_id).map { person(it) }) }
      end

      def save_staff(request, _call)
        handle do
          id = request.id.empty? ? nil : request.id
          person(Staff.save(@db, merchant_id: request.merchant_id, id:, name: request.name, pin: request.pin,
                                 location_ids: request.location_ids.to_a))
        end
      end

      def remove_staff(request, _call)
        handle { person(Staff.remove(@db, merchant_id: request.merchant_id, id: request.id)) }
      end

      private

      def person(row)
        V1::StaffMember.new(**row.slice(:id, :name, :location_ids), locked: row[:pin_misses] >= Staff::MOST_MISSES)
      end
    end
  end
end
