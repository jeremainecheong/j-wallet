# frozen_string_literal: true

module App
  # POST /app/organisations/:organisation_id/invites (email, role, locations) also sends
  # an open invite again; DELETE .../invites/:id withdraws one.
  # POST /app/invites/preview (token) shows an invite before sign-in: a POST,
  # so the token stays out of request logs. POST /app/invites/:id/accept.
  class InvitesController < BaseController
    skip_before_action :authenticate_member!, only: :preview

    def create
      request = V1::CreateInviteRequest.new(actor:, email: string_param(:email), role: string_param(:role).upcase,
                                            within: location_limit)
      created = accounts.create_invite(request, deadline:)
      invite = TeamPresenter.invite(created.invite)
      invite["dev_token"] = created.token if SandboxDisplay.on?
      render json: invite, status: :created
    end

    def destroy
      accounts.revoke_invite(V1::RevokeInviteRequest.new(actor:, invite_id: params[:id].to_s), deadline:)
      head :no_content
    end

    def preview
      invite = accounts.preview_invite(V1::PreviewInviteRequest.new(token: string_param(:token)), deadline:)
      render json: TeamPresenter.invite(invite)
    end

    def accept
      joined = accounts.accept_invite(V1::AcceptInviteRequest.new(user_id:, invite_id: params[:id].to_s), deadline:)
      render json: TeamPresenter.organisation(joined)
    end
  end
end
