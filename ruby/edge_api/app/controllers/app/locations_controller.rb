# frozen_string_literal: true

module App
  # /app/organisations/:organisation_id/locations: the places a shop sells
  # from. merchant_id picks which of the organisation's merchants, as on the
  # rewards page.
  #
  #   GET     open locations; with closed=1, closed ones too
  #   POST    open one: name, address
  #   PATCH   /:id change it
  #   DELETE  /:id close it; its past sales still say where they were made
  class LocationsController < BaseController
    before_action { @organisation = request.get? ? require_membership! : require_permission!("account.manage") }

    def index
      request = V1::ListLocationsRequest.new(merchant_id:, closed: params[:closed] == "1")
      rows = at_their_locations(@organisation, locations.list_locations(request, deadline:).locations, &:id)
      render json: list(rows.map { LocationPresenter.call(it) })
    end

    def create = save("", "location.opened")
    def update = save(params[:id].to_s, "location.changed")

    def destroy
      request = V1::CloseLocationRequest.new(merchant_id:, id: params[:id].to_s)
      show(locations.close_location(request, deadline:), "location.closed")
    end

    private

    def save(id, action)
      request = V1::SaveLocationRequest.new(merchant_id:, id:, name: string_param(:name), address: string_param(:address))
      show(locations.save_location(request, deadline:), action)
    end

    def show(location, action)
      record(action, target: location.name)
      render json: LocationPresenter.call(location)
    end

    def locations = CoreClient.locations
    def merchant_id = merchant_of(@organisation)
  end
end
