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
        handle { V1::ListStaffResponse.new(staff: Staff.list(@db, **asked(request)).map { person(it) }) }
      end

      def save_staff(request, _call)
        handle do
          person(Staff.save(@db, **asked(request), id: given(request.id), name: request.name, pin: request.pin,
                                                   location_ids: request.location_ids.to_a))
        end
      end

      def remove_staff(request, _call)
        handle { person(Staff.remove(@db, **asked(request), id: request.id)) }
      end

      def get_staff_settings(request, _call)
        handle { settings(Staff::Shifts.settings(@db, merchant_id: request.merchant_id)) }
      end

      def set_staff_settings(request, _call)
        handle do
          asked = request.settings or raise ArgumentError, "settings are required"
          settings(Staff::Shifts.set_settings(@db, merchant_id: request.merchant_id, clock: asked.clock,
                                                   share_tips: asked.share_tips))
        end
      end

      def list_shifts(request, _call)
        handle do
          from = time!(request.from, "from")
          to = time!(request.to, "to")
          rows = Staff::Shifts.list(@db, **asked(request), from:, to:, location_id: given(request.location_id))
          V1::ListShiftsResponse.new(shifts: rows.map { shift(it) })
        end
      end

      def save_shift(request, _call)
        handle do
          times = { started_at: time!(request.started_at, "started_at"), ended_at: time(request.ended_at) }
          named(Staff::Shifts.save(@db, **asked(request), **times, id: given(request.id), staff_id: request.staff_id,
                                                                   location_id: given(request.location_id),
                                                                   changed_by: given(request.user_id)))
        end
      end

      def delete_shift(request, _call)
        handle { named(Staff::Shifts.delete(@db, **asked(request), id: request.id)) }
      end

      private

      def asked(request) = { merchant_id: request.merchant_id, within: within(request.within) }
      def settings(row) = V1::StaffSettings.new(**row)
      def named(row) = shift(row.merge(name: Staff.names(@db, [row[:staff_id]])[row[:staff_id]]))

      def shift(row)
        V1::Shift.new(**row.slice(:id, :staff_id, :name), location_id: row[:location_id].to_s, changed: !row[:changed_by].nil?,
                                                          started_at: moment(row[:started_at]), ended_at: moment(row[:ended_at]))
      end

      def given(text) = text.empty? ? nil : text

      def person(row)
        V1::StaffMember.new(**row.slice(:id, :name, :location_ids), locked: row[:pin_misses] >= Staff::MOST_MISSES)
      end
    end
  end
end
