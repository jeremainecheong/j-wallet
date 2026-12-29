# frozen_string_literal: true

module App
  # /app/organisations/:organisation_id/staff?merchant_id=: the people who
  # stand at a shop's tills. They have a PIN and no account.
  #
  #   GET     everyone, by name
  #   POST    add someone: name, pin, locations (ids; none for everywhere)
  #   PATCH   /:id change them; without a pin the old one stays
  #   DELETE  /:id they leave; their past sales keep their name
  class StaffController < BaseController
    before_action { @organisation = require_permission!(request.get? ? "business.view" : "team.manage", "location.run") }

    def index
      people = staff.list_staff(V1::ListStaffRequest.new(merchant_id:, within:), deadline:).staff
      render json: list(people.map { StaffPresenter.call(it) })
    end

    def create = save("", "staff.added")
    def update = save(params[:id].to_s, string_param(:pin).empty? ? "staff.changed" : "staff.pin_changed")

    def destroy
      request = V1::RemoveStaffRequest.new(merchant_id:, within:, id: params[:id].to_s)
      show(staff.remove_staff(request, deadline:), "staff.removed")
    end

    private

    def save(id, action)
      request = V1::SaveStaffRequest.new(merchant_id:, within:, id:, name: string_param(:name), pin: string_param(:pin),
                                         location_ids: Array(params[:locations]).first(MOST_LOCATIONS).map(&:to_s))
      show(staff.save_staff(request, deadline:), action)
    end

    def show(person, action)
      record(action, target: person.name)
      render json: StaffPresenter.call(person)
    end

    def staff = CoreClient.staff
    def within = @organisation.within
    def merchant_id = merchant_of(@organisation)
  end
end
