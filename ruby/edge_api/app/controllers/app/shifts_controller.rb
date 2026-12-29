# frozen_string_literal: true

module App
  # /app/organisations/:organisation_id/shifts?merchant_id=: when the till staff worked. Times are unix seconds.
  #
  #   GET     from, to (at most 35 days), location
  #   POST    add one: staff, location, started, ended (none while they work)
  #   PATCH   /:id correct it
  #   DELETE  /:id take it away
  class ShiftsController < BaseController
    include UnixTimes

    before_action { @organisation = require_permission!(request.get? ? "business.view" : "team.manage", "location.run") }

    def index
      request = V1::ListShiftsRequest.new(merchant_id:, within:, from: time_param(:from), to: time_param(:to),
                                          location_id: string_param(:location))
      render json: list(staff.list_shifts(request, deadline:).shifts.map { StaffPresenter.shift(it) })
    end

    def create = save("", "shift.added")
    def update = save(params[:id].to_s, "shift.changed")

    def destroy
      request = V1::DeleteShiftRequest.new(merchant_id:, within:, id: params[:id].to_s)
      show(staff.delete_shift(request, deadline:), "shift.removed")
    end

    private

    def save(id, action)
      request = V1::SaveShiftRequest.new(merchant_id:, within:, id:, user_id:, staff_id: string_param(:staff),
                                         location_id: string_param(:location), started_at: time_param(:started),
                                         ended_at: time_param(:ended, required: false))
      show(staff.save_shift(request, deadline:), action)
    end

    def show(shift, action)
      record(action, target: shift.name)
      render json: StaffPresenter.shift(shift)
    end

    def staff = CoreClient.staff
    def within = @organisation.within
    def merchant_id = merchant_of(@organisation)
  end
end
