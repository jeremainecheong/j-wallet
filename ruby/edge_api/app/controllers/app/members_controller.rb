# frozen_string_literal: true

module App
  # PATCH and DELETE /app/organisations/:organisation_id/members/:id, where id
  # is the member's user id. PATCH takes role and, for a manager or cashier,
  # locations: ids, or left out for everywhere. Members may delete themselves to leave.
  class MembersController < BaseController
    def update
      request = V1::ChangeMemberRoleRequest.new(actor:, member_id: params[:id].to_s, role: string_param(:role).upcase,
                                                within: location_limit)
      accounts.change_member_role(request, deadline:)
      head :no_content
    end

    def destroy
      accounts.remove_member(V1::RemoveMemberRequest.new(actor:, member_id: params[:id].to_s), deadline:)
      head :no_content
    end
  end
end
