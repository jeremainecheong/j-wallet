# frozen_string_literal: true

module App
  # PATCH and DELETE /app/organisations/:organisation_id/members/:id, where id
  # is the member's user id. Members may delete themselves to leave.
  class MembersController < BaseController
    def update
      request = V1::ChangeMemberRoleRequest.new(actor:, member_id: params[:id].to_s, role: string_param(:role).upcase)
      accounts.change_member_role(request, deadline:)
      head :no_content
    end

    def destroy
      accounts.remove_member(V1::RemoveMemberRequest.new(actor:, member_id: params[:id].to_s), deadline:)
      head :no_content
    end
  end
end
