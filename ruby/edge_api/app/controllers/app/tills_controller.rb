# frozen_string_literal: true

module App
  # /app/organisations/:organisation_id/tills?merchant_id=: the tills a shop
  # sells on, each at one of its locations.
  #
  #   GET     open tills
  #   POST    add one: name, location (required when the shop has locations)
  #   PATCH   /:id change it
  #   DELETE  /:id take it away; its past sales still say where they were made
  class TillsController < BaseController
    before_action { @organisation = request.get? ? require_membership! : require_permission!("account.manage") }

    def index
      request = V1::ListTillRegistersRequest.new(merchant_id:)
      rows = at_their_locations(@organisation, till.list_till_registers(request, deadline:).registers, &:location_id)
      render json: list(rows.map { TillPresenter.register(it) })
    end

    def create = save("", "till.opened")
    def update = save(params[:id].to_s, "till.renamed")

    def destroy
      request = V1::CloseTillRegisterRequest.new(merchant_id:, id: params[:id].to_s)
      show(till.close_till_register(request, deadline:), "till.closed")
    end

    private

    def save(id, action)
      request = V1::SaveTillRegisterRequest.new(merchant_id:, id:, name: string_param(:name),
                                                location_id: string_param(:location))
      show(till.save_till_register(request, deadline:), action)
    end

    def show(register, action)
      record(action, target: [register.name, register.location_name.presence].compact.join(", "))
      render json: TillPresenter.register(register)
    end

    def till = CoreClient.till
    def merchant_id = merchant_of(@organisation)
  end
end
