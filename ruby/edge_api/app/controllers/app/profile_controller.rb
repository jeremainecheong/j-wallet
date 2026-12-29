# frozen_string_literal: true

module App
  # GET /app/profile: the signed-in user, their organisations and the invites
  # waiting for them. PATCH /app/profile (name).
  class ProfileController < BaseController
    def show
      profile = accounts.get_profile(V1::UserRef.new(user_id:), deadline:)
      render json: { user: TeamPresenter.user(profile.user),
                     organisations: profile.organisations.map { TeamPresenter.organisation(it) },
                     invites: profile.invites.map { TeamPresenter.invite(it) } }
    end

    def update
      user = accounts.rename_user(V1::RenameUserRequest.new(user_id:, name: string_param(:name)), deadline:)
      render json: TeamPresenter.user(user)
    end
  end
end
